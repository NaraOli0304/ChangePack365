function Add-CP365CollectionLimitation {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$CasePath,
        [Parameter(Mandatory)][ValidateSet('Microsoft365DSC')][string]$Source,
        [Parameter(Mandatory)][ValidateSet('before', 'after')][string]$Phase,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Reason
    )

    $context = Get-CP365CaseContext -CasePath $CasePath
    if (-not $Reason.Trim()) { throw 'Reason must contain non-whitespace text.' }
    if (-not $PSCmdlet.ShouldProcess($context.Root, "Record $Source $Phase as not collected")) { return }

    Write-CP365LedgerEvent -CasePath $context.Root -EventType 'CollectionNotCollected' -Payload @{
        source = $Source
        phase = $Phase
        status = 'NotCollected'
        reason = $Reason.Trim()
    }
}
