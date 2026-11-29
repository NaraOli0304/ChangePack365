function Read-CP365SamlMetadata {
    param([Parameter(Mandatory)][string]$Path)

    $file = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($file -isnot [System.IO.FileInfo]) { throw 'SAML metadata must be a file.' }

    $settings = [System.Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $settings.MaxCharactersInDocument = 4194304
    $stream = $file.OpenRead()
    try {
        $reader = [System.Xml.XmlReader]::Create($stream, $settings)
        try {
            $document = [System.Xml.XmlDocument]::new()
            $document.XmlResolver = $null
            $document.Load($reader)
        } finally {
            $reader.Dispose()
        }
    } finally {
        $stream.Dispose()
    }

    $namespaces = [System.Xml.XmlNamespaceManager]::new($document.NameTable)
    $namespaces.AddNamespace('md', 'urn:oasis:names:tc:SAML:2.0:metadata')
    $namespaces.AddNamespace('ds', 'http://www.w3.org/2000/09/xmldsig#')
    $entity = $document.SelectSingleNode('/md:EntityDescriptor', $namespaces)
    if ($null -eq $entity -or [string]::IsNullOrWhiteSpace($entity.GetAttribute('entityID'))) {
        throw 'Expected a single SAML EntityDescriptor with an entityID.'
    }

    [pscustomobject]@{ Entity = $entity; Namespaces = $namespaces }
}
