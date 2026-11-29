function Compare-CP365MaesterResults {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CasePath,
        [Parameter(Mandatory)][string]$BeforePath,
        [Parameter(Mandatory)][string]$AfterPath
    )

    $context = Get-CP365CaseContext -CasePath $CasePath
    $reports = @(
        Get-Content -LiteralPath $BeforePath -Raw | ConvertFrom-Json -Depth 100
        Get-Content -LiteralPath $AfterPath -Raw | ConvertFrom-Json -Depth 100
    )
    $expectedTenant = [string]$context.Contract.target.tenantId
    $expectedAccount = [string]$context.Contract.target.account
    $maps = @()
    $versions = @()

    foreach ($report in $reports) {
        if ([string]$report.TenantId -ne $expectedTenant -or
            [string]$report.Account -ine $expectedAccount) {
            throw 'Maester report tenant/account does not match the case contract.'
        }
        if ($null -eq $report.CurrentVersion -or $null -eq $report.Tests) {
            throw 'Maester report is missing its version or test results.'
        }
        $versions += '{0}.{1}.{2}' -f $report.CurrentVersion.Major,
            $report.CurrentVersion.Minor, $report.CurrentVersion.Build
        $map = @{}
        foreach ($test in $report.Tests) {
            $id = [string]$test.Id
            $status = [string]$test.Result
            if ([string]::IsNullOrWhiteSpace($id) -or
                $status -notin @('Passed', 'Failed', 'Skipped', 'Error', 'Investigate', 'NotRun')) {
                throw 'Maester report contains a test without a valid ID or result.'
            }
            if ($map.ContainsKey($id)) { throw "Maester report contains duplicate test ID '$id'." }
            $map[$id] = $status
        }
        $maps += ,$map
    }

    if ($versions[0] -ne $versions[1]) {
        throw 'Maester versions differ; results cannot be compared as one regression run.'
    }
    $beforeIds = @($maps[0].Keys | Sort-Object)
    $afterIds = @($maps[1].Keys | Sort-Object)
    if (@(Compare-Object $beforeIds $afterIds).Count -gt 0) {
        throw 'Maester test IDs differ; results cannot be compared as one regression run.'
    }

    $changes = @(
        foreach ($id in $beforeIds) {
            $beforeStatus = $maps[0][$id]
            $afterStatus = $maps[1][$id]
            if ($beforeStatus -eq $afterStatus) { continue }
            $classification = if ($beforeStatus -eq 'Passed' -and $afterStatus -eq 'Failed') {
                'Regression'
            } elseif ($beforeStatus -eq 'Failed' -and $afterStatus -eq 'Passed') {
                'Improvement'
            } elseif ($beforeStatus -in @('Passed', 'Failed', 'Investigate') -and
                $afterStatus -in @('Error', 'Skipped', 'NotRun')) {
                'CoverageLoss'
            } else {
                'Changed'
            }
            [pscustomobject]@{
                id = $id
                before = $beforeStatus
                after = $afterStatus
                classification = $classification
            }
        }
    )
    $selectedIds = @($beforeIds | Where-Object {
        $maps[0][$_] -ne 'NotRun' -or $maps[1][$_] -ne 'NotRun'
    })
    $incompleteIds = @($selectedIds | Where-Object {
        $maps[0][$_] -in @('Error', 'Skipped', 'NotRun') -or
        $maps[1][$_] -in @('Error', 'Skipped', 'NotRun')
    })
    $summary = [ordered]@{
        testCount = $beforeIds.Count
        selectedCount = $selectedIds.Count
        statusChanges = $changes.Count
        regressions = @($changes | Where-Object classification -eq 'Regression').Count
        improvements = @($changes | Where-Object classification -eq 'Improvement').Count
        coverageLoss = @($changes | Where-Object classification -eq 'CoverageLoss').Count
        unchangedFailures = @($beforeIds | Where-Object {
            $maps[0][$_] -eq 'Failed' -and $maps[1][$_] -eq 'Failed'
        }).Count
        incompleteTests = $incompleteIds.Count
    }
    $result = [ordered]@{
        schemaVersion = '1.0'
        source = 'Maester'
        moduleVersion = $versions[0]
        tenantFingerprint = [string]$context.Contract.target.fingerprint
        beforeSha256 = Get-CP365Hash -Path $BeforePath
        afterSha256 = Get-CP365Hash -Path $AfterPath
        summary = $summary
        changes = $changes
        incompleteTestIds = $incompleteIds
    }
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffffffZ')
    $path = Join-Path $context.Root "diff/maester-$stamp.json"
    ConvertTo-Json -InputObject $result -Depth 20 |
        Set-Content -LiteralPath $path -Encoding utf8
    Write-CP365LedgerEvent -CasePath $context.Root -EventType 'MaesterResultsCompared' -Payload @{
        reportHash = Get-CP365Hash -Path $path
        regressions = $summary.regressions
        coverageLoss = $summary.coverageLoss
        incompleteTests = $summary.incompleteTests
    } | Out-Null

    [pscustomobject]@{
        Summary = [pscustomobject]$summary
        Changes = $changes
        Path = $path
        Complete = ($summary.incompleteTests -eq 0)
    }
}
