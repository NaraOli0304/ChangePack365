function Save-CP365IntuneUpdatePolicySnapshot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CasePath,
        [Parameter(Mandatory)][ValidateSet('before', 'after')][string]$Phase,
        [Parameter(Mandatory)][guid]$PolicyId
    )

    Save-CP365IntunePolicySnapshot @PSBoundParameters `
        -PolicyCollectionPath '/v1.0/deviceManagement/deviceConfigurations' `
        -PolicyType 'windowsUpdateForBusinessConfiguration' `
        -EvidencePrefix 'intune-update-policy' -LedgerResource 'IntuneWindowsUpdatePolicy'
}
