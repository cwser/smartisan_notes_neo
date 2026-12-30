use argon2::{Algorithm, Argon2, Params, Version};
use base64::{Engine as _, engine::general_purpose::STANDARD as B64};
use chacha20poly1305::{
    XChaCha20Poly1305, XNonce,
    aead::{Aead, KeyInit, Payload},
};
use rand::RngCore;
use thiserror::Error;
use zeroize::{Zeroize, ZeroizeOnDrop};

const ENVELOPE_PREFIX: &str = "SNNEO1:";
const SALT_LEN: usize = 16;
const NONCE_LEN: usize = 24;
const KEY_LEN: usize = 32;

#[derive(Debug, Error)]
pub enum CryptoError {
    #[error("Key derivation failed: {0}")]
    Kdf(String),
    #[error("Encryption failed")]
    Encrypt,
    #[error("Decryption failed: invalid passphrase or corrupted ciphertext")]
    Decrypt,
    #[error("Invalid ciphertext envelope format")]
    InvalidFormat,
}

#[derive(Clone, Zeroize, ZeroizeOnDrop)]
pub struct VaultKey([u8; KEY_LEN]);

impl VaultKey {
    pub fn as_bytes(&self) -> &[u8; KEY_LEN] {
        &self.0
    }
}

/// Mobile-friendly Argon2id parameters (~32 MiB memory, 2 iterations, 1 lane):
/// strong against brute-force while keeping mobile unlock snappy (<150ms).
fn argon2_instance() -> Result<Argon2<'static>, CryptoError> {
    let params =
        Params::new(32 * 1024, 2, 1, Some(KEY_LEN)).map_err(|e| CryptoError::Kdf(e.to_string()))?;
    Ok(Argon2::new(Algorithm::Argon2id, Version::V0x13, params))
}

pub fn generate_salt() -> [u8; SALT_LEN] {
    let mut salt = [0u8; SALT_LEN];
    rand::thread_rng().fill_bytes(&mut salt);
    salt
}

pub fn derive_key(passphrase: &str, salt: &[u8; SALT_LEN]) -> Result<VaultKey, CryptoError> {
    let mut key = [0u8; KEY_LEN];
    argon2_instance()?
        .hash_password_into(passphrase.as_bytes(), salt, &mut key)
        .map_err(|e| CryptoError::Kdf(e.to_string()))?;
    Ok(VaultKey(key))
}

/// Encrypts UTF-8 text into a self-contained authenticated envelope bound to `aad` (e.g., note_id).
pub fn encrypt_with_passphrase(
    passphrase: &str,
    aad: &[u8],
    plaintext: &str,
) -> Result<String, CryptoError> {
    let salt = generate_salt();
    let key = derive_key(passphrase, &salt)?;
    encrypt_with_key(&key, &salt, aad, plaintext.as_bytes())
}

pub fn encrypt_with_key(
    key: &VaultKey,
    salt: &[u8; SALT_LEN],
    aad: &[u8],
    plaintext: &[u8],
) -> Result<String, CryptoError> {
    let cipher = XChaCha20Poly1305::new(key.as_bytes().into());
    let mut nonce_bytes = [0u8; NONCE_LEN];
    rand::thread_rng().fill_bytes(&mut nonce_bytes);
    let nonce = XNonce::from_slice(&nonce_bytes);

    let ciphertext = cipher
        .encrypt(
            nonce,
            Payload {
                msg: plaintext,
                aad,
            },
        )
        .map_err(|_| CryptoError::Encrypt)?;

    let mut blob = Vec::with_capacity(SALT_LEN + NONCE_LEN + ciphertext.len());
    blob.extend_from_slice(salt);
    blob.extend_from_slice(&nonce_bytes);
    blob.extend_from_slice(&ciphertext);
    Ok(format!("{ENVELOPE_PREFIX}{}", B64.encode(blob)))
}

pub fn decrypt_with_passphrase(
    passphrase: &str,
    aad: &[u8],
    envelope: &str,
) -> Result<String, CryptoError> {
    let encoded = envelope
        .trim()
        .strip_prefix(ENVELOPE_PREFIX)
        .ok_or(CryptoError::InvalidFormat)?;
    let blob = B64
        .decode(encoded)
        .map_err(|_| CryptoError::InvalidFormat)?;
    if blob.len() < SALT_LEN + NONCE_LEN + 16 {
        return Err(CryptoError::InvalidFormat);
    }

    let mut salt = [0u8; SALT_LEN];
    salt.copy_from_slice(&blob[..SALT_LEN]);
    let key = derive_key(passphrase, &salt)?;
    let bytes = decrypt_raw_with_key(&key, aad, &blob[SALT_LEN..])?;
    String::from_utf8(bytes).map_err(|_| CryptoError::Decrypt)
}

pub fn decrypt_with_key(
    key: &VaultKey,
    aad: &[u8],
    envelope: &str,
) -> Result<Vec<u8>, CryptoError> {
    let encoded = envelope
        .trim()
        .strip_prefix(ENVELOPE_PREFIX)
        .ok_or(CryptoError::InvalidFormat)?;
    let blob = B64
        .decode(encoded)
        .map_err(|_| CryptoError::InvalidFormat)?;
    if blob.len() < SALT_LEN + NONCE_LEN + 16 {
        return Err(CryptoError::InvalidFormat);
    }
    decrypt_raw_with_key(key, aad, &blob[SALT_LEN..])
}

fn decrypt_raw_with_key(
    key: &VaultKey,
    aad: &[u8],
    nonce_and_ct: &[u8],
) -> Result<Vec<u8>, CryptoError> {
    let cipher = XChaCha20Poly1305::new(key.as_bytes().into());
    let nonce = XNonce::from_slice(&nonce_and_ct[..NONCE_LEN]);
    let ciphertext = &nonce_and_ct[NONCE_LEN..];
    cipher
        .decrypt(
            nonce,
            Payload {
                msg: ciphertext,
                aad,
            },
        )
        .map_err(|_| CryptoError::Decrypt)
}

/// Creates a verifier token stored in local settings to validate the master passphrase
/// without ever storing the passphrase itself.
pub fn create_passphrase_verifier(passphrase: &str) -> Result<String, CryptoError> {
    encrypt_with_passphrase(
        passphrase,
        b"smartisan-neo-vault-verifier",
        "VALID_VAULT_V1",
    )
}

pub fn verify_passphrase(passphrase: &str, verifier: &str) -> bool {
    match decrypt_with_passphrase(passphrase, b"smartisan-neo-vault-verifier", verifier) {
        Ok(v) => v == "VALID_VAULT_V1",
        Err(_) => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encrypt_decrypt_roundtrip_and_aad_binding() {
        let secret = "这是我的私密日记，坚果云也看不懂 🔐";
        let env = encrypt_with_passphrase("my-strong-pass", b"note-123", secret).unwrap();
        assert!(env.starts_with("SNNEO1:"));
        let plain = decrypt_with_passphrase("my-strong-pass", b"note-123", &env).unwrap();
        assert_eq!(plain, secret);

        // Wrong passphrase must fail
        assert!(decrypt_with_passphrase("wrong", b"note-123", &env).is_err());
        // Tampered note_id (AAD) must fail
        assert!(decrypt_with_passphrase("my-strong-pass", b"note-999", &env).is_err());
    }

    #[test]
    fn vault_verifier_works() {
        let v = create_passphrase_verifier("smartisan-2026").unwrap();
        assert!(verify_passphrase("smartisan-2026", &v));
        assert!(!verify_passphrase("wrong-pass", &v));
    }
}
