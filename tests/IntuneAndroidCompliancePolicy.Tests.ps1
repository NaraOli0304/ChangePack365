BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../ChangePack365.psd1') -Force
}

Describe 'Intune Android Enterprise compliance policy snapshots' {
    BeforeEach {
        $script:policyId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
        $script:policyUri = "https://graph.microsoft.com/beta/deviceManagement/deviceCompliancePolicies/$script:policyId"
        $script:assignmentsUri = "$script:policyUri/assignments"
        $script:nextUri = "$script:assignmentsUri`?`$skiptoken=next"
        $script:graphContext = [pscustomobject]@{
            TenantId = '11111111-2222-4333-8444-555555555555'
            Account = 'operator@contoso.example'
            AuthType = 'Delegated'
            Environment = 'Global'
            Scopes = @('DeviceManagementConfiguration.Read.All')
        }
        $script:policy = @{
            '@odata.type' = '#microsoft.graph.androidDeviceOwnerCompliancePolicy'
            id = $script:policyId
            osMinimumVersion = '14.0'
        }
        $script:exclusion = @{
            id = 'exclude-lab'
            target = @{
                '@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget'
                groupId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
            }
        }
        $script:pilot = @{
            id = 'include-pilot'
            target = @{
                '@odata.type' = '#microsoft.graph.groupAssignmentTarget'
                groupId = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
                deviceAndAppManagementAssignmentFilterType = 'include'
                deviceAndAppManagementAssignmentFilterId = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd'
            }
        }
        $script:allUsers = @{
            id = 'all-users'
            target = @{ '@odata.type' = '#microsoft.graph.allLicensedUsersAssignmentTarget' }
        }
        $script:responses = @{
            $script:policyUri = $script:policy
            $script:assignmentsUri = @{ value = @($script:exclusion); '@odata.nextLink' = $script:nextUri }
            $script:nextUri = @{ value = @() }
        }
        $script:requests = [System.Collections.Generic.List[string]]::new()
        function global:Get-MgContext { $script:graphContext }
        function global:Invoke-MgGraphRequest {
            param([string]$Method, [string]$Uri)
            if ($Method -ne 'GET' -or -not $script:responses.ContainsKey($Uri)) {
                throw "Unexpected Graph request: $Method $Uri"
            }
            $script:requests.Add($Uri)
            $response = $script:responses[$Uri]
            if ($response -is [System.Exception]) { throw $response }
            return $response
        }

        $caseArguments = @{
            CaseId = 'ANDROID-' + [guid]::NewGuid().ToString('N')
            Title = 'Fictional Android compliance pilot'
            TenantId = $script:graphContext.TenantId
            TenantDisplayName = 'Contoso'
            Account = $script:graphContext.Account
            Workload = 'Intune'
            RootPath = Join-Path $TestDrive 'cases'
            ExpectedChange = @(
                @{ path = '$.policy.osMinimumVersion'; operation = 'Modified' }
                @{ path = '$.assignments.include-pilot.*'; operation = 'Added' }
            )
        }
        $script:case = New-CP365Case @caseArguments
    }

    AfterEach {
        Remove-Item Function:\Get-MgContext -ErrorAction SilentlyContinue
        Remove-Item Function:\Invoke-MgGraphRequest -ErrorAction SilentlyContinue
    }

    It 'classifies the approved pilot separately from All Users and preserves filters and exclusions' {
        $before = Save-CP365IntuneAndroidCompliancePolicySnapshot -CasePath $script:case.Path -Phase before -PolicyId $script:policyId
        $script:policy.osMinimumVersion = '15.0'
        $script:responses[$script:nextUri].value = @($script:pilot, $script:allUsers)
        $after = Save-CP365IntuneAndroidCompliancePolicySnapshot -CasePath $script:case.Path -Phase after -PolicyId $script:policyId

        $after.ReadOnly | Should -BeTrue
        $after.AssignmentCount | Should -Be 3
        $after.Fingerprint | Should -Be $script:case.Fingerprint
        $script:requests.Count | Should -Be 6
        $snapshot = Get-Content -LiteralPath $after.Path -Raw | ConvertFrom-Json -AsHashtable
        ($snapshot.assignments.Keys -join ',') | Should -Be 'all-users,exclude-lab,include-pilot'
        $snapshot.assignments['exclude-lab'].target.'@odata.type' | Should -Be '#microsoft.graph.exclusionGroupAssignmentTarget'
        $snapshot.assignments['include-pilot'].target.deviceAndAppManagementAssignmentFilterId | Should -Be $script:pilot.target.deviceAndAppManagementAssignmentFilterId
        $snapshot.assignments['include-pilot'].target.deviceAndAppManagementAssignmentFilterType | Should -Be 'include'

        $diff = Compare-CP365Snapshot -CasePath $script:case.Path -BeforePath $before.Path -AfterPath $after.Path
        ($diff.Changes | Where-Object path -EQ '$.policy.osMinimumVersion').classification | Should -Be 'Expected'
        $pilotChanges = @($diff.Changes | Where-Object path -Like '$.assignments.include-pilot.*')
        $pilotChanges.Count | Should -Be 5
        @($pilotChanges | Where-Object classification -NE 'Expected').Count | Should -Be 0
        $unexpected = @($diff.Changes | Where-Object classification -EQ 'Unexpected')
        ($unexpected.path -join ',') | Should -Be '$.assignments.all-users.id,$.assignments.all-users.target.@odata.type'
        $events = Get-Content (Join-Path $script:case.Path 'ledger.jsonl') | ConvertFrom-Json
        @($events | Where-Object { $_.eventType -eq 'GraphSnapshotCollected' -and $_.payload.resource -eq 'IntuneAndroidCompliancePolicy' }).Count | Should -Be 2
        (Test-CP365Ledger -CasePath $script:case.Path).Valid | Should -BeTrue
    }

    It 'preserves a successful empty assignment collection' {
        $script:responses[$script:assignmentsUri] = @{ value = @() }
        $result = Save-CP365IntuneAndroidCompliancePolicySnapshot -CasePath $script:case.Path -Phase before -PolicyId $script:policyId
        $result.AssignmentCount | Should -Be 0
        $snapshot = Get-Content -LiteralPath $result.Path -Raw | ConvertFrom-Json -AsHashtable
        $snapshot.assignments.Count | Should -Be 0
    }

    It 'rejects a different account before a Graph request' {
        $script:graphContext.Account = 'other@contoso.example'
        { Save-CP365IntuneAndroidCompliancePolicySnapshot -CasePath $script:case.Path -Phase before -PolicyId $script:policyId } | Should -Throw '*account mismatch*'
        $script:requests.Count | Should -Be 0
    }

    It 'rejects an Android work profile response before collecting assignments' {
        $script:policy['@odata.type'] = '#microsoft.graph.androidWorkProfileCompliancePolicy'
        { Save-CP365IntuneAndroidCompliancePolicySnapshot -CasePath $script:case.Path -Phase before -PolicyId $script:policyId } | Should -Throw '*androidDeviceOwnerCompliancePolicy*'
        $script:requests.Count | Should -Be 1
    }

    It 'rejects a continuation that switches the Graph API version' {
        $script:responses[$script:assignmentsUri]['@odata.nextLink'] = $script:nextUri.Replace('/beta/', '/v1.0/')
        { Save-CP365IntuneAndroidCompliancePolicySnapshot -CasePath $script:case.Path -Phase before -PolicyId $script:policyId } | Should -Throw '*continuation link*'
        $script:requests.Count | Should -Be 2
    }

    It 'leaves no snapshot or success record when a later page returns 403' {
        $script:responses[$script:nextUri] = [System.InvalidOperationException]::new('Synthetic HTTP 403 Forbidden.')
        { Save-CP365IntuneAndroidCompliancePolicySnapshot -CasePath $script:case.Path -Phase before -PolicyId $script:policyId } | Should -Throw '*403 Forbidden*'
        @(Get-ChildItem -LiteralPath (Join-Path $script:case.Path 'before')).Count | Should -Be 0
        @(Get-Content (Join-Path $script:case.Path 'ledger.jsonl')).Count | Should -Be 1
    }

    It 'rejects an assignment with a missing target type' {
        $script:responses[$script:nextUri].value = @(@{ id = 'incomplete'; target = @{} })
        { Save-CP365IntuneAndroidCompliancePolicySnapshot -CasePath $script:case.Path -Phase before -PolicyId $script:policyId } | Should -Throw '*missing target type*'
        @(Get-ChildItem -LiteralPath (Join-Path $script:case.Path 'before')).Count | Should -Be 0
    }
}
