use super::*;
use anyhow::ensure;
use core_crypto::{
    create_passphrase_verifier, decrypt_with_passphrase, encrypt_with_passphrase, verify_passphrase,
};

fn decrypt(note: &Note, pass: &str) -> Result<String> {
    let payload = note
        .encrypted_payload
        .as_deref()
        .context("私密便签缺少密文")?;
    Ok(decrypt_with_passphrase(pass, note.id.as_bytes(), payload)?)
}

fn write_locked(tx: &Connection, note: &mut Note, pass: &str, text: &str) -> Result<()> {
    ensure!(!pass.is_empty(), "请输入密码");
    note.encrypted_payload = Some(encrypt_with_passphrase(pass, note.id.as_bytes(), text)?);
    note.is_locked = true;
    note.content.clear();
    note.refresh_derived_fields();
    note.rev += 1;
    note.updated_at = Utc::now();
    NoteStore::save_note_tx(tx, note, true, false)
}

fn archive(tx: &Connection, id: &str, pass: &str) -> Result<()> {
    let versions = NoteStore::read_versions(tx, id)?;
    if versions.is_empty() {
        return Ok(());
    }
    let aad = format!("history:{id}");
    let payload =
        encrypt_with_passphrase(pass, aad.as_bytes(), &serde_json::to_string(&versions)?)?;
    tx.execute(
        "INSERT OR REPLACE INTO locked_history VALUES (?1, ?2)",
        params![id, payload],
    )?;
    tx.execute("DELETE FROM note_versions WHERE note_id=?1", [id])?;
    Ok(())
}

fn restore_history(tx: &Connection, id: &str, pass: &str) -> Result<()> {
    let payload: Option<String> = tx
        .query_row(
            "SELECT payload FROM locked_history WHERE note_id=?1",
            [id],
            |r| r.get(0),
        )
        .optional()?;
    if let Some(payload) = payload {
        let json = decrypt_with_passphrase(pass, format!("history:{id}").as_bytes(), &payload)?;
        for v in serde_json::from_str::<Vec<NoteVersion>>(&json)? {
            tx.execute(
                "INSERT INTO note_versions VALUES (?1,?2,?3,?4,?5,?6)",
                params![
                    v.id,
                    id,
                    v.content,
                    v.content_hash,
                    v.word_count,
                    v.created_at.to_rfc3339()
                ],
            )?;
        }
        tx.execute("DELETE FROM locked_history WHERE note_id=?1", [id])?;
    }
    Ok(())
}

impl NoteStore {
    pub(super) fn migrate_locked_metadata(&self) -> Result<()> {
        if self.get_setting("vault_metadata_v2")?.is_some() {
            return Ok(());
        }
        let conn = self.lock_conn();
        let tx = conn.unchecked_transaction()?;
        for mut note in Self::read_sync_notes(&tx)?
            .into_iter()
            .filter(|n| n.is_locked)
        {
            ensure!(
                note.content.is_empty() && note.encrypted_payload.is_some(),
                "旧版私密便签需要修复"
            );
            note.refresh_derived_fields();
            tx.execute("UPDATE notes SET title=?1, excerpt=?2, content_hash=?3, word_count=0, char_count=0,
                has_images=0, first_image_hash=NULL, checklist_done=0, checklist_total=0,
                tags_json='[]', wiki_links_json='[]', attachments_json='[]' WHERE id=?4",
                params![note.title,note.excerpt,note.content_hash,note.id])?;
            tx.execute(
                "UPDATE sync_base_snapshots SET base_content='' WHERE note_id=?1",
                [&note.id],
            )?;
            tx.execute(
                "INSERT OR REPLACE INTO sync_dirty VALUES (?1,?2)",
                params![note.id, Utc::now().to_rfc3339()],
            )?;
        }
        tx.execute(
            "INSERT INTO settings VALUES ('vault_metadata_v2','true')",
            [],
        )?;
        tx.commit()?;
        Ok(())
    }

    pub fn lock_note(&self, id: &str, pass: &str) -> Result<Note> {
        let conn = self.lock_conn();
        let tx = conn.unchecked_transaction()?;
        let mut note = Self::read_note(&tx, id)?.context("便签不存在")?;
        if !note.is_locked {
            archive(&tx, id, pass)?;
            let text = std::mem::take(&mut note.content);
            write_locked(&tx, &mut note, pass, &text)?;
        }
        tx.commit()?;
        Ok(note)
    }

    pub fn decrypt_locked_note_content(&self, id: &str, pass: &str) -> Result<String> {
        let conn = self.lock_conn();
        let tx = conn.unchecked_transaction()?;
        let note = Self::read_note(&tx, id)?.context("便签不存在")?;
        let text = decrypt(&note, pass)?;
        // Legacy versions can be sealed only after a successful unlock.
        archive(&tx, id, pass)?;
        tx.commit()?;
        Ok(text)
    }

    pub fn unlock_note_permanently(&self, id: &str, pass: &str) -> Result<Note> {
        let conn = self.lock_conn();
        let tx = conn.unchecked_transaction()?;
        let mut note = Self::read_note(&tx, id)?.context("便签不存在")?;
        note.content = decrypt(&note, pass)?;
        restore_history(&tx, id, pass)?;
        note.is_locked = false;
        note.encrypted_payload = None;
        note.rev += 1;
        note.updated_at = Utc::now();
        note.refresh_derived_fields();
        Self::save_note_tx(&tx, &note, true, true)?;
        tx.commit()?;
        Ok(note)
    }

    pub fn update_locked_note_content(&self, id: &str, pass: &str, text: &str) -> Result<Note> {
        let conn = self.lock_conn();
        let tx = conn.unchecked_transaction()?;
        let mut note = Self::read_note(&tx, id)?.context("便签不存在")?;
        decrypt(&note, pass)?;
        archive(&tx, id, pass)?;
        write_locked(&tx, &mut note, pass, text)?;
        tx.commit()?;
        Ok(note)
    }

    pub fn change_passphrase(&self, old: &str, new: &str) -> Result<()> {
        let conn = self.lock_conn();
        let tx = conn.unchecked_transaction()?;
        let verifier: String = tx.query_row(
            "SELECT value FROM settings WHERE key='vault_verifier'",
            [],
            |r| r.get(0),
        )?;
        ensure!(
            !new.is_empty() && verify_passphrase(old, &verifier),
            "密码错误"
        );
        for mut note in Self::read_sync_notes(&tx)?
            .into_iter()
            .filter(|n| n.is_locked)
        {
            let text = decrypt(&note, old)?;
            restore_history(&tx, &note.id, old)?;
            archive(&tx, &note.id, new)?;
            write_locked(&tx, &mut note, new, &text)?;
        }
        tx.execute(
            "UPDATE settings SET value=?1 WHERE key='vault_verifier'",
            [create_passphrase_verifier(new)?],
        )?;
        tx.commit()?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn private_note_roundtrip_and_atomic_password_change() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let db = NoteStore::open(dir.path())?;
        db.set_setting("vault_verifier", &create_passphrase_verifier("1111")?)?;
        let n = db.create_note(None, "敏感标题\n#秘密 [[隐私]]")?;
        let locked = db.lock_note(&n.id, "1111")?;
        assert!(!serde_json::to_string(&locked)?.contains("敏感"));
        assert!(!core_domain::to_markdown_document(&locked)?.contains("敏感"));
        assert!(db.list_versions(&n.id)?.is_empty());
        assert!(db.search_notes("敏感", 10)?.is_empty());
        assert!(
            db.update_locked_note_content(&n.id, "wrong", "覆盖")
                .is_err()
        );
        let updated = db.update_locked_note_content(&n.id, "1111", "新内容")?;
        assert_ne!(updated.content_hash, locked.content_hash);
        db.soft_delete_note(&n.id)?;
        let other = db.create_note(None, "其他")?;
        db.lock_note(&other.id, "2222")?;
        assert!(db.change_passphrase("1111", "3333").is_err());
        assert_eq!(db.decrypt_locked_note_content(&n.id, "1111")?, "新内容");
        db.unlock_note_permanently(&other.id, "2222")?;
        db.change_passphrase("1111", "3333")?;
        assert!(db.decrypt_locked_note_content(&n.id, "1111").is_err());
        assert_eq!(db.unlock_note_permanently(&n.id, "3333")?.content, "新内容");
        assert_eq!(db.list_versions(&n.id)?[0].content, n.content);
        Ok(())
    }
}
