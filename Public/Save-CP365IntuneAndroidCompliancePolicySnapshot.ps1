function Save-CP365IntuneAndroidCompliancePolicySnapshot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CasePath,
        [Parameter(Mandatory)][ValidateSet('before', 'after')][string]$Phase,
        [Parameter(Mandatory)][guid]$PolicyId
    )

    Save-CP365IntunePolicySnapshot @PSBoundParameters `
        -PolicyCollectionPath '/beta/deviceManagement/deviceCompliancePolicies' `
        -PolicyType 'androidDeviceOwnerCompliancePolicy' `
        -EvidencePrefix 'intune-android-compliance-policy' -LedgerResource 'IntuneAndroidCompliancePolicy' -AssignmentsById
}
