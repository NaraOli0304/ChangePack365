# Offline SAML metadata checks

`Test-CP365SamlMetadata` compares the application (SP) metadata's Entity ID and Reply URL (ACS) with approved values. It also checks whether identity provider (IdP) metadata publishes the expected X.509 certificate for signing. Use the application metadata, Entra federation metadata for the intended application, and a SHA-256 fingerprint of the separately approved signing certificate in binary DER encoding. On a DER `.cer` file, `(Get-FileHash -Algorithm SHA256 -LiteralPath './approved-signing.der.cer').Hash` produces that fingerprint.

```powershell
$parameters = @{
    ServiceProviderMetadataPath = './sp-metadata.xml'
    IdentityProviderMetadataPath = './idp-metadata.xml'
    ExpectedEntityId = 'https://app.example.test/saml'
    ExpectedAcsUrl = 'https://app.example.test/saml/acs'
    ExpectedSigningCertificateSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath './approved-signing.der.cer').Hash
}
Test-CP365SamlMetadata @parameters
```

The result shows the three comparisons individually. Entity ID and ACS comparisons are case-sensitive and exact. The expected ACS must be an HTTPS URL. The check looks for the expected ACS among the published endpoints and the expected certificate among signing-capable keys, including keys with no use specified. This accommodates certificate rollover. Confirm the approved values from the relevant application environment before using the result.

Supply separate SAML 2.0 `EntityDescriptor` documents with one applicable role per file. Malformed XML, DTDs, invalid certificate data and ambiguous roles cause an error. The command only reads the supplied files. It makes no network calls, does not validate XML signatures, certificate trust or expiration, identify the key currently in use, or test a live sign-in. Keep metadata and output in approved internal storage.

- [Microsoft Entra federation metadata](https://learn.microsoft.com/en-us/entra/identity-platform/federation-metadata)
- [Set up a SAML enterprise application](https://learn.microsoft.com/en-us/entra/identity/enterprise-apps/add-application-portal-setup-sso)
