BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'ChangePack365.psd1') -Force
}

Describe 'Explicit collection limitation' {
    It 'records missing DSC in the ledger and prevents an aligned case summary' {
        $case = New-CP365Case -CaseId 'LAB-DSC' -Title 'Fictional lab' `
            -TenantId '11111111-2222-4333-8444-555555555555' `
            -TenantDisplayName 'Contoso Lab' -Account 'operator@contoso.example' `
            -RootPath $TestDrive
        '{"state":"disabled"}' | Set-Content (Join-Path $TestDrive 'before.json')
        '{"state":"enabled"}' | Set-Content (Join-Path $TestDrive 'after.json')
        Compare-CP365Snapshot -CasePath $case.Path `
            -BeforePath (Join-Path $TestDrive 'before.json') `
            -AfterPath (Join-Path $TestDrive 'after.json') | Out-Null

        $before = @(New-CP365StakeholderSummary -CasePath $case.Path -Language pt-BR)
        $before[0].Decision | Should -Be 'REVIEW'

        Add-CP365CollectionLimitation -CasePath $case.Path -Source Microsoft365DSC `
            -Phase before -Reason 'AADSTS530035 during lab sign-in' | Out-Null
        $summary = @(New-CP365StakeholderSummary -CasePath $case.Path -Language pt-BR)
        $summary[0].Decision | Should -Be 'REVIEW'
        (Get-Content $summary[0].Path -Raw) | Should -Match 'Não coletado: Microsoft365DSC \(before\)'
        (Get-Content $summary[0].Path -Raw) | Should -Match 'AADSTS530035'

        $report = Export-CP365HtmlReport -CasePath $case.Path
        (Get-Content $report.FullName -Raw) | Should -Match 'Não coletado'
        (Test-CP365Ledger -CasePath $case.Path).Valid | Should -BeTrue
        $event = @(Get-Content (Join-Path $case.Path 'ledger.jsonl') | ConvertFrom-Json |
            Where-Object eventType -eq 'CollectionNotCollected')
        $event.Count | Should -Be 1
        $event[0].payload.status | Should -Be 'NotCollected'
    }

    It 'marks a clean snapshot comparison incomplete when DSC was not collected' {
        $case = New-CP365Case -CaseId 'LAB-CLEAN' -Title 'Fictional lab' `
            -TenantId '11111111-2222-4333-8444-555555555555' `
            -TenantDisplayName 'Contoso Lab' -Account 'operator@contoso.example' `
            -RootPath $TestDrive -ExpectedChange @(@{ path = '$.state'; operation = 'Modified' })
        '{"state":"disabled"}' | Set-Content (Join-Path $TestDrive 'before-clean.json')
        '{"state":"enabled"}' | Set-Content (Join-Path $TestDrive 'after-clean.json')
        Compare-CP365Snapshot -CasePath $case.Path `
            -BeforePath (Join-Path $TestDrive 'before-clean.json') `
            -AfterPath (Join-Path $TestDrive 'after-clean.json') | Out-Null
        Add-CP365CollectionLimitation -CasePath $case.Path -Source Microsoft365DSC `
            -Phase after -Reason 'Export unavailable in lab' | Out-Null
        $summary = @(New-CP365StakeholderSummary -CasePath $case.Path -Language en)
        $summary[0].Decision | Should -Be 'INCOMPLETE'
        (Get-Content $summary[0].Path -Raw) | Should -Match 'Not collected: Microsoft365DSC \(after\)'
        $report = Export-CP365HtmlReport -CasePath $case.Path -Language en
        (Get-Content $report.FullName -Raw) | Should -Match 'INCOMPLETE'
    }

    It 'does not write an empty reason or a WhatIf event' {
        $case = New-CP365Case -CaseId 'LAB-NO-ENTRY' -Title 'Fictional lab' `
            -TenantId '11111111-2222-4333-8444-555555555555' `
            -TenantDisplayName 'Contoso Lab' -Account 'operator@contoso.example' -RootPath $TestDrive
        { Add-CP365CollectionLimitation -CasePath $case.Path -Source Microsoft365DSC -Phase before -Reason '  ' } | Should -Throw
        Add-CP365CollectionLimitation -CasePath $case.Path -Source Microsoft365DSC -Phase before -Reason 'Not collected' -WhatIf
        @(Get-Content (Join-Path $case.Path 'ledger.jsonl')).Count | Should -Be 1
    }
}
