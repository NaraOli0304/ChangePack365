function Get-CP365CollectionLimitations {
    param([Parameter(Mandatory)][string]$CasePath)

    $context = Get-CP365CaseContext -CasePath $CasePath
    @(Get-Content -LiteralPath $context.LedgerPath | Where-Object { $_ } |
        ConvertFrom-Json -Depth 100 | Where-Object { $_.eventType -eq 'CollectionNotCollected' } |
        ForEach-Object { $_.payload })
}
