function Test-CP365SamlMetadata {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ServiceProviderMetadataPath,
        [Parameter(Mandatory)][string]$IdentityProviderMetadataPath,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$ExpectedEntityId,
        [Parameter(Mandatory)][uri]$ExpectedAcsUrl,
        [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ExpectedSigningCertificateSha256
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    if (-not $ExpectedAcsUrl.IsAbsoluteUri -or $ExpectedAcsUrl.Scheme -ne 'https' -or
        $ExpectedAcsUrl.UserInfo -or $ExpectedAcsUrl.Fragment) {
        throw 'ExpectedAcsUrl must be an absolute HTTPS URL without user information or a fragment.'
    }

    $sp = Read-CP365SamlMetadata -Path $ServiceProviderMetadataPath
    $idp = Read-CP365SamlMetadata -Path $IdentityProviderMetadataPath
    $saml2 = 'urn:oasis:names:tc:SAML:2.0:protocol'
    $spRoles = @($sp.Entity.SelectNodes('md:SPSSODescriptor', $sp.Namespaces) | Where-Object {
        ($_.GetAttribute('protocolSupportEnumeration') -split '\s+') -ccontains $saml2
    })
    $idpRoles = @($idp.Entity.SelectNodes('md:IDPSSODescriptor', $idp.Namespaces) | Where-Object {
        ($_.GetAttribute('protocolSupportEnumeration') -split '\s+') -ccontains $saml2
    })
    if ($spRoles.Count -ne 1 -or $idpRoles.Count -ne 1) {
        throw 'Expected one SAML 2.0 SP role and one SAML 2.0 IdP role in their respective metadata files.'
    }

    $acsUrls = @(
        foreach ($endpoint in $spRoles[0].SelectNodes('md:AssertionConsumerService', $sp.Namespaces)) {
            $location = $endpoint.GetAttribute('Location')
            if ([string]::IsNullOrWhiteSpace($location)) { throw 'SAML ACS endpoint is missing its Location.' }
            $location
        }
    )
    $certificates = $idpRoles[0].SelectNodes("md:KeyDescriptor[not(@use) or @use='signing']/ds:KeyInfo/ds:X509Data/ds:X509Certificate", $idp.Namespaces)
    $certificateHashes = [System.Collections.Generic.List[string]]::new()
    foreach ($node in $certificates) {
        $bytes = [Convert]::FromBase64String($node.InnerText)
        if ([System.Security.Cryptography.X509Certificates.X509Certificate2]::GetCertContentType($bytes) -ne
            [System.Security.Cryptography.X509Certificates.X509ContentType]::Cert) {
            throw 'An IdP signing key entry does not contain a single X.509 certificate.'
        }
        $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($bytes)
        try {
            $certificateHashes.Add($certificate.GetCertHashString([System.Security.Cryptography.HashAlgorithmName]::SHA256))
        } finally {
            $certificate.Dispose()
        }
    }

    $entityId = $sp.Entity.GetAttribute('entityID')
    $entityMatches = $entityId -ceq $ExpectedEntityId
    $acsMatches = $acsUrls -ccontains $ExpectedAcsUrl.OriginalString
    $certificateMatches = $certificateHashes -contains $ExpectedSigningCertificateSha256
    [pscustomobject]@{
        Matches                         = $entityMatches -and $acsMatches -and $certificateMatches
        EntityIdMatches                 = $entityMatches
        AcsUrlMatches                   = $acsMatches
        SigningCertificateMatches       = $certificateMatches
        ServiceProviderEntityId         = $entityId
        IdentityProviderEntityId        = $idp.Entity.GetAttribute('entityID')
        AcsUrls                         = $acsUrls
        SigningCertificateSha256        = @($certificateHashes | Sort-Object -Unique)
    }
}
