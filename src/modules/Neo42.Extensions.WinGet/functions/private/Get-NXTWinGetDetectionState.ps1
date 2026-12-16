function Get-NXTWinGetDetectionState {
	<#
	.SYNOPSIS
	Gets the state of the custom detection of this module from the session variables.
	.DESCRIPTION
	Outputs nothing if the custom detection is not active. This is the case for user parts, if the application is not detectable or if the package script defined its own detection.
	#>
	[OutputType([PSADTNXT.WinGet.Correlation.NxtDetectionState])]
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[ValidateNotNull()]
		[PSADTNXT.Foundation.NxtDeploymentSession]
		$ADTSession
	)

	if ($ADTSession.NXT.DeploymentType.IsMachinePart -and
		$ADTSession.NXT.Detection.Enabled -and
		$null -eq $ADTSession.NXT.Detection.Criteria -and
		$ADTSession.NXT.Variables.ContainsKey($script:DetectionVariableName)
	) {
		return $ADTSession.NXT.Variables[$script:DetectionVariableName]
	}
}
