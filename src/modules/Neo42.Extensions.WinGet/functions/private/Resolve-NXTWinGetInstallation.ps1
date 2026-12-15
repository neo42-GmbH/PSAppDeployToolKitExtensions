function Resolve-NXTWinGetInstallation {
	<#
	.SYNOPSIS
	Identifies the application registered by the installer and updates the detection status.
	.DESCRIPTION
	Called by the deployment hooks after the installation. Installers may register the application late, so it is searched until the timeout is reached.
	.PARAMETER Timeout
	The maximum time to wait for the application.
	#>
	[CmdletBinding()]
	param (
		[PSADTNXT.Attributes.NxtTimeSpanTransformation()]
		[System.TimeSpan]
		$Timeout = '00:01:00'
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
			if (-not ([PSADTNXT.WinGet.Correlation.NxtDetectionState]$state = Get-NXTWinGetDetectionState -ADTSession $adtSession)) { return }

			[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]$correlator = $state.Correlator
			# Without a snapshot, no installer was started, e.g. because reinstallations are disabled
			if ($correlator.HasSnapshot) {
				[System.DateTime]$endTime = [System.DateTime]::Now.Add($Timeout)
				while ($true) {
					# Read the applications only once per attempt and silently, as this is repeated until the application is registered
					[PSADT.Types.InstalledApplication[]]$registered = @(Get-NXTApplication -Store $correlator.Criteria.Store -InformationAction SilentlyContinue)
					[PSADT.Types.InstalledApplication[]]$matched = @($registered | Where-Object -FilterScript $correlator.Criteria.Filter)
					if (($application = $correlator.Correlate($registered, $matched))) { break }

					if ($endTime -lt [System.DateTime]::Now) {
						# The same version may already have been installed without the package. The installer does not change the registration in this case.
						if (($application = $correlator.CorrelateByVersion($registered, $adtSession.NXT.Detection.TargetVersion, $adtSession.NXT.Detection.VersionMatchMode))) { break }

						[System.Collections.Hashtable]$errorParams = @{
							Exception    = [System.Management.Automation.ItemNotFoundException]::new("The installed application could not be identified within [$($Timeout.TotalSeconds)s] after the installation. Reason: [$($correlator.Reason)].")
							Category     = [System.Management.Automation.ErrorCategory]::InvalidResult
							ErrorId      = 'NoApplicationFound'
							TargetObject = $correlator.Criteria
						}
						throw (New-ADTErrorRecord @errorParams)
					}
					Start-Sleep -Milliseconds 500
				}

				Write-ADTLogEntry -Message "Identified the installed application [$($application.DisplayName)] with the key [$($application.PSChildName)]. Reason: [$($correlator.Reason)]."
				$state.ApplicationCriteria = [PSADTNXT.Application.NxtApplicationCriteria]::new($application.Store, $application.PSChildName)
			}

			Update-NXTWinGetDetectionStatus
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
