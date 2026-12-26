use anyhow::{anyhow, Context};
use aws_lc_rs::digest::{digest, SHA256};
use rcgen::{CertificateParams, DistinguishedName, DnType, KeyPair, PKCS_ECDSA_P256_SHA256};
use rustls::pki_types::pem::PemObject;
use rustls::pki_types::{CertificateDer, PrivateKeyDer};

#[derive(Clone)]
pub struct Identity {
    pub private_key_pem: String,
    pub certificate_pem: String,
    pub fingerprint: String,
}

impl std::fmt::Debug for Identity {
    // Keep the private key out of logs and panic messages
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Identity")
            .field("fingerprint", &self.fingerprint)
            .finish_non_exhaustive()
    }
}

impl Identity {
    pub fn generate() -> anyhow::Result<Self> {
        let key = KeyPair::generate_for(&PKCS_ECDSA_P256_SHA256)?;
        let mut params = CertificateParams::default();
        params.distinguished_name = DistinguishedName::new();
        params
            .distinguished_name
            .push(DnType::CommonName, "Tabiyomi device");
        let certificate = params.self_signed(&key)?;

        Ok(Self {
            private_key_pem: key.serialize_pem(),
            certificate_pem: certificate.pem(),
            fingerprint: fingerprint(certificate.der()),
        })
    }

    pub fn from_pem(private_key_pem: &str, certificate_pem: &str) -> anyhow::Result<Self> {
        let identity = Self {
            private_key_pem: private_key_pem.to_owned(),
            certificate_pem: certificate_pem.to_owned(),
            fingerprint: fingerprint_of_pem(certificate_pem)?,
        };
        let provider = rustls::crypto::aws_lc_rs::default_provider();
        rustls::sign::CertifiedKey::from_der(
            vec![identity.certificate_der()?],
            identity.private_key_der()?,
            &provider,
        )
        .context("the private key does not belong to the certificate")?;
        Ok(identity)
    }

    pub(crate) fn certificate_der(&self) -> anyhow::Result<CertificateDer<'static>> {
        CertificateDer::from_pem_slice(self.certificate_pem.as_bytes())
            .map_err(|e| anyhow!("invalid certificate: {e}"))
    }

    pub(crate) fn private_key_der(&self) -> anyhow::Result<PrivateKeyDer<'static>> {
        PrivateKeyDer::from_pem_slice(self.private_key_pem.as_bytes())
            .map_err(|e| anyhow!("invalid private key: {e}"))
    }
}

pub fn fingerprint(der: &[u8]) -> String {
    digest(&SHA256, der)
        .as_ref()
        .iter()
        .map(|byte| format!("{byte:02X}"))
        .collect()
}

pub fn fingerprint_of_pem(certificate_pem: &str) -> anyhow::Result<String> {
    let der = CertificateDer::from_pem_slice(certificate_pem.as_bytes())
        .map_err(|e| anyhow!("invalid certificate: {e}"))?;
    Ok(fingerprint(&der))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_new_identity_is_fingerprinted_by_its_certificate() {
        let identity = Identity::generate().unwrap();

        assert_eq!(identity.fingerprint.len(), 64);
        assert!(identity
            .fingerprint
            .chars()
            .all(|c| c.is_ascii_digit() || ('A'..='F').contains(&c)));
        assert_eq!(
            identity.fingerprint,
            fingerprint_of_pem(&identity.certificate_pem).unwrap()
        );
        assert_ne!(
            identity.fingerprint,
            Identity::generate().unwrap().fingerprint
        );
    }

    #[test]
    fn debug_output_leaves_out_the_private_key() {
        let identity = Identity::generate().unwrap();
        let shown = format!("{identity:?}");

        assert!(shown.contains(&identity.fingerprint));
        assert!(!shown.contains("PRIVATE KEY"));
        assert!(!shown.contains(&identity.private_key_pem));
    }

    #[test]
    fn a_stored_identity_reads_back_the_same() {
        let identity = Identity::generate().unwrap();
        let stored =
            Identity::from_pem(&identity.private_key_pem, &identity.certificate_pem).unwrap();

        assert_eq!(stored.fingerprint, identity.fingerprint);
    }

    #[test]
    fn a_key_from_another_identity_is_refused() {
        let one = Identity::generate().unwrap();
        let other = Identity::generate().unwrap();

        assert!(Identity::from_pem(&other.private_key_pem, &one.certificate_pem).is_err());
        assert!(Identity::from_pem("not a key", &one.certificate_pem).is_err());
        assert!(Identity::from_pem(&one.private_key_pem, "not a certificate").is_err());
    }
}
