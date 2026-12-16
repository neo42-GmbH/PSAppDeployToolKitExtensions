function Update-NXTWinGetDetectionStatus {
	<#
	.SYNOPSIS
	Updates the custom detection status of the session for a WinGet package.
	.DESCRIPTION
	Called by the deployment hooks. The session has no detection criteria, so the toolkit relies on the status set by this function.
	As soon as the application is known, only this application is relevant. Until then, it is searched with the WinGet manifest.
	Does nothing, if the package script defined its own detection criteria.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'This is an internal function.')]
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
			if (-not ([PSADTNXT.WinGet.Correlation.NxtDetectionState]$state = Get-NXTWinGetDetectionState -ADTSession $adtSession)) { return }

			# Use the default detection of the toolkit, including its version comparison, but only for this evaluation
			[PSADTNXT.Deployment.NxtInstallationDetection]$detection = $adtSession.NXT.Detection
			try {
				$detection.Criteria = $state.CurrentCriteria
				Update-NXTDetectionStatus -ADTSession $adtSession
			}
			finally {
				$detection.Criteria = $null
			}

			# The toolkit (un)hides the application of the detection criteria. Without criteria, it has to be a managed application.
			if ($state.ManagedCriteria) {
				$null = $adtSession.NXT.ManagedApplications.Remove($state.ManagedCriteria)
				$state.ManagedCriteria = $null
			}
			if (-not $detection.Application) { return }
			$state.ApplicationCriteria = [PSADTNXT.Application.NxtApplicationCriteria]::new($detection.Application.Store, $detection.Application.PSChildName)

			# Like the toolkit, always unhide the application before the deployment, but only hide it afterwards if this is configured
			if (($detection.Hide -or $adtSession.NXT.LastRunHookPoint -ne [PSADTNXT.Deployment.DeploymentHookPoint]::CustomInstallAndReinstallAndSoftMigrationEnd) -and
				-not $adtSession.NXT.ManagedApplications.Contains($state.ApplicationCriteria)
			) {
				$adtSession.NXT.ManagedApplications.Add($state.ApplicationCriteria)
				$state.ManagedCriteria = $state.ApplicationCriteria
			}
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
