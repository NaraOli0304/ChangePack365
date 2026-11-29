BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../ChangePack365.psd1') -Force
}

Describe 'Maester regression comparison' {
    BeforeEach {
        $case = New-CP365Case -CaseId "MAESTER-$([guid]::NewGuid().ToString('N'))" -Title 'Maester comparison' `
            -TenantId '11111111-2222-4333-8444-555555555555' `
            -TenantDisplayName 'Contoso Lab' -Account 'operator@contoso.example' `
            -RootPath $TestDrive
        $script:CasePath = $case.Path
        $script:BeforePath = Join-Path $TestDrive 'maester-before.json'
        $script:AfterPath = Join-Path $TestDrive 'maester-after.json'
        $script:Report = @{
            TenantId = '11111111-2222-4333-8444-555555555555'
            Account = 'operator@contoso.example'
            CurrentVersion = @{ Major = 2; Minor = 3; Build = 0 }
            Tests = @(
                @{ Id = 'MT.1'; Result = 'Passed' }
                @{ Id = 'MT.2'; Result = 'Failed' }
                @{ Id = 'MT.3'; Result = 'Skipped' }
                @{ Id = 'MT.4'; Result = 'NotRun' }
            )
        }
        $script:Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $BeforePath
    }

    It 'separates a new regression from an unchanged failure and incomplete test' {
        $Report.Tests[0].Result = 'Failed'
        $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $AfterPath

        $result = Compare-CP365MaesterResults -CasePath $CasePath `
            -BeforePath $BeforePath -AfterPath $AfterPath

        $result.Summary.testCount | Should -Be 4
        $result.Summary.selectedCount | Should -Be 3
        $result.Summary.regressions | Should -Be 1
        $result.Summary.unchangedFailures | Should -Be 1
        $result.Summary.incompleteTests | Should -Be 1
        $result.Complete | Should -BeFalse
        $result.Changes[0].id | Should -Be 'MT.1'
        (Test-CP365Ledger -CasePath $CasePath).Valid | Should -BeTrue
        $saved = Get-Content -LiteralPath $result.Path -Raw | ConvertFrom-Json
        $saved.beforeSha256 | Should -Be (Get-FileHash -LiteralPath $BeforePath -Algorithm SHA256).Hash.ToLowerInvariant()
        (Get-Content -LiteralPath $result.Path -Raw) | Should -Not -Match 'operator@contoso.example'
    }

    It 'reports no regression when the same test statuses remain unchanged' {
        $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $AfterPath

        $result = Compare-CP365MaesterResults -CasePath $CasePath `
            -BeforePath $BeforePath -AfterPath $AfterPath

        $result.Summary.statusChanges | Should -Be 0
        $result.Summary.regressions | Should -Be 0
        $result.Summary.unchangedFailures | Should -Be 1
        $result.Summary.incompleteTests | Should -Be 1
    }

    It 'rejects a different test set without writing a comparison' {
        $Report.Tests[0].Id = 'MT.OTHER'
        $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $AfterPath

        { Compare-CP365MaesterResults -CasePath $CasePath `
            -BeforePath $BeforePath -AfterPath $AfterPath } | Should -Throw '*test IDs differ*'
        @(Get-ChildItem -LiteralPath (Join-Path $CasePath 'diff') -File).Count | Should -Be 0
    }

    It 'rejects a different tenant or account' {
        $Report.Account = 'different@contoso.example'
        $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $AfterPath

        { Compare-CP365MaesterResults -CasePath $CasePath `
            -BeforePath $BeforePath -AfterPath $AfterPath } | Should -Throw '*tenant/account*'
    }
}
