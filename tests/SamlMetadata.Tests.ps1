BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../ChangePack365.psd1') -Force

    function New-TestSamlCertificate {
        $key = [System.Security.Cryptography.RSA]::Create(2048)
        try {
            $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
                'CN=SAML test only', $key,
                [System.Security.Cryptography.HashAlgorithmName]::SHA256,
                [System.Security.Cryptography.RSASignaturePadding]::Pkcs1
            )
            $now = [DateTimeOffset]::UtcNow
            $certificate = $request.CreateSelfSigned($now.AddDays(-1), $now.AddDays(1))
            try {
                @{
                    Base64 = [Convert]::ToBase64String($certificate.RawData)
                    Hash   = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($certificate.RawData))
                }
            } finally {
                $certificate.Dispose()
            }
        } finally {
            $key.Dispose()
        }
    }

    $primary = New-TestSamlCertificate
    $rollover = New-TestSamlCertificate
    $spXml = @'
<md:EntityDescriptor xmlns:md="urn:oasis:names:tc:SAML:2.0:metadata" entityID="urn:example:test:app">
  <md:SPSSODescriptor protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">
    <md:AssertionConsumerService index="0" Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST" Location="https://app.example.test/ACS"/>
    <md:AssertionConsumerService index="1" Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST" Location="https://app.example.test/ACS-secondary"/>
  </md:SPSSODescriptor>
</md:EntityDescriptor>
'@
    $idpXml = @"
<EntityDescriptor xmlns="urn:oasis:names:tc:SAML:2.0:metadata" xmlns:ds="http://www.w3.org/2000/09/xmldsig#" entityID="urn:example:test:idp">
  <IDPSSODescriptor protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">
    <KeyDescriptor use="signing"><ds:KeyInfo><ds:X509Data><ds:X509Certificate>$($primary.Base64)</ds:X509Certificate></ds:X509Data></ds:KeyInfo></KeyDescriptor>
    <KeyDescriptor><ds:KeyInfo><ds:X509Data><ds:X509Certificate>$($rollover.Base64)</ds:X509Certificate></ds:X509Data></ds:KeyInfo></KeyDescriptor>
  </IDPSSODescriptor>
</EntityDescriptor>
"@
}

Describe 'Test-CP365SamlMetadata' {
    BeforeEach {
        $parameters = @{
            ServiceProviderMetadataPath = Join-Path $TestDrive 'sp.xml'
            IdentityProviderMetadataPath = Join-Path $TestDrive 'idp.xml'
            ExpectedEntityId = 'urn:example:test:app'
            ExpectedAcsUrl = 'https://app.example.test/ACS-secondary'
            ExpectedSigningCertificateSha256 = $rollover.Hash
        }
        Set-Content -LiteralPath $parameters.ServiceProviderMetadataPath -Value $spXml
        Set-Content -LiteralPath $parameters.IdentityProviderMetadataPath -Value $idpXml
    }

    It 'matches a secondary ACS and a signing-capable rollover certificate' {
        $result = Test-CP365SamlMetadata @parameters
        $result.Matches | Should -BeTrue
        $result.EntityIdMatches | Should -BeTrue
        $result.AcsUrlMatches | Should -BeTrue
        $result.SigningCertificateMatches | Should -BeTrue
        ($result.SigningCertificateSha256 -join ',') | Should -Be ((@($primary.Hash, $rollover.Hash) | Sort-Object) -join ',')
    }

    It 'reports entity and ACS case differences independently of the certificate' {
        $parameters.ExpectedEntityId = 'urn:example:test:APP'
        $parameters.ExpectedAcsUrl = 'https://app.example.test/acs-secondary'
        $result = Test-CP365SamlMetadata @parameters
        $result.Matches | Should -BeFalse
        $result.EntityIdMatches | Should -BeFalse
        $result.AcsUrlMatches | Should -BeFalse
        $result.SigningCertificateMatches | Should -BeTrue
    }

    It 'rejects a certificate advertised for encryption only' {
        Set-Content -LiteralPath $parameters.IdentityProviderMetadataPath -Value $idpXml.Replace('<KeyDescriptor>', '<KeyDescriptor use="encryption">')
        $result = Test-CP365SamlMetadata @parameters
        $result.Matches | Should -BeFalse
        $result.AcsUrlMatches | Should -BeTrue
        $result.SigningCertificateMatches | Should -BeFalse
        $result.SigningCertificateSha256 | Should -Be $primary.Hash
    }

    It 'reports missing signing certificates as a mismatch' {
        $withoutKeys = [regex]::Replace($idpXml, '<KeyDescriptor.*?</KeyDescriptor>', '')
        Set-Content -LiteralPath $parameters.IdentityProviderMetadataPath -Value $withoutKeys
        $result = Test-CP365SamlMetadata @parameters
        $result.SigningCertificateMatches | Should -BeFalse
        $result.SigningCertificateSha256.Count | Should -Be 0
    }

    It 'fails on malformed XML' {
        Set-Content -LiteralPath $parameters.ServiceProviderMetadataPath -Value '<EntityDescriptor>'
        { Test-CP365SamlMetadata @parameters } | Should -Throw
    }

    It 'prohibits a DTD in otherwise valid SP metadata' {
        Set-Content -LiteralPath $parameters.ServiceProviderMetadataPath -Value ('<!DOCTYPE md:EntityDescriptor>' + $spXml)
        { Test-CP365SamlMetadata @parameters } | Should -Throw
    }

    It 'rejects an entity outside the SAML metadata namespace' {
        Set-Content -LiteralPath $parameters.ServiceProviderMetadataPath -Value '<EntityDescriptor entityID="urn:example:test:app"/>'
        { Test-CP365SamlMetadata @parameters } | Should -Throw '*single SAML EntityDescriptor*'
    }

    It 'fails when the supplied signing certificate is malformed' {
        Set-Content -LiteralPath $parameters.IdentityProviderMetadataPath -Value $idpXml.Replace($primary.Base64, 'invalid*')
        { Test-CP365SamlMetadata @parameters } | Should -Throw
    }

    It 'fails if the role is for a different protocol' {
        Set-Content -LiteralPath $parameters.ServiceProviderMetadataPath -Value $spXml.Replace('SAML:2.0:protocol', 'SAML:1.0:protocol')
        { Test-CP365SamlMetadata @parameters } | Should -Throw '*one SAML 2.0 SP role*'
    }

    It 'requires an absolute HTTPS ACS' {
        $parameters.ExpectedAcsUrl = '/ACS'
        { Test-CP365SamlMetadata @parameters } | Should -Throw '*absolute HTTPS URL*'
    }
}
