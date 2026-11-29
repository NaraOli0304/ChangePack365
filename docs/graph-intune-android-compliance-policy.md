# Intune Android Enterprise compliance policy snapshots

Use `Save-CP365IntuneAndroidCompliancePolicySnapshot` to capture one corporate Android Enterprise compliance policy and all its declared assignments before and after an approved change.

The command verifies the tenant and account against the case fingerprint. It requires an existing Global delegated Microsoft Graph session with `DeviceManagementConfiguration.Read.All` and sufficient Intune access. It reads only `GET /beta/deviceManagement/deviceCompliancePolicies/{id}` and the same policy's `/assignments` collection. The beta API exposes the `androidDeviceOwnerCompliancePolicy` response type, which the collector requires. Capture runs separately from policy changes.

```powershell
$before = Save-CP365IntuneAndroidCompliancePolicySnapshot -CasePath $case.Path -Phase before -PolicyId $policyId
# An authorized operator makes the approved change separately.
$after = Save-CP365IntuneAndroidCompliancePolicySnapshot -CasePath $case.Path -Phase after -PolicyId $policyId
$comparison = Compare-CP365Snapshot -CasePath $case.Path -BeforePath $before.Path -AfterPath $after.Path
$comparison.Changes
```

Set `$policyId` to the verified policy GUID and create the case with the intended tenant and account before collection. The JSON preserves policy settings and source timestamps from Graph, along with included groups, excluded groups, and assignment filters. Assignments are keyed by Graph assignment ID so adding one target does not shift the comparison paths of existing targets. Use narrow expected paths such as `$.policy.osMinimumVersion` or `$.assignments.<assignment-id>.*` with the intended operation. Review both the assignment ID and its target. An added All Users assignment has target type `#microsoft.graph.allLicensedUsersAssignmentTarget` and is unexpected unless its change paths are covered by the case contract.

If Graph rejects a request, a page is malformed, the target type is missing, or pagination leaves the original collection, the collector stops before saving a snapshot. Keep snapshots and the case ledger in approved internal storage. Assignments record intended targeting. Use device status and group membership evidence to verify who received the policy.

- [Get androidDeviceOwnerCompliancePolicy](https://learn.microsoft.com/graph/api/intune-deviceconfig-androiddeviceownercompliancepolicy-get?view=graph-rest-beta)
- [List deviceCompliancePolicyAssignments](https://learn.microsoft.com/graph/api/intune-deviceconfig-devicecompliancepolicyassignment-list?view=graph-rest-beta)
