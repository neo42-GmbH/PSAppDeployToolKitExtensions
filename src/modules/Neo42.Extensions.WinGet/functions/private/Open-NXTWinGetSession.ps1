function Open-NXTWinGetSession {
	<#
	.SYNOPSIS
	This function is called on the first call of the Open-ADTSession function.
	#>
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[PSADT.Module.DeploymentSession]$adtSession = Get-ADTSession

			# Validate we are in a WinGet compatible environment
			if ($adtSession -isnot [PSADTNXT.Foundation.NxtDeploymentSession]) {
				Write-ADTLogEntry -Severity Error -Message 'The WinGet module is only compatible with a [NxtDeploymentSession] session class.'
				return
			}

			[System.IO.FileInfo]$installerManifest = [System.IO.Path]::Combine($adtSession.NXT.DeployAppScript.Directory.FullName, 'neo42WingetConfig.json')
			if (-not $installerManifest.Exists) {
				Write-ADTLogEntry -Severity Error -Message "The WinGet module could not find an appropriate manifest at [$($installerManifest.FullName)]. This module is only intended to be used by neo42 WinGet packages."
				return
			}

			# Read the WinGet manifest file and update the session information accordingly
			[PSADTNXT.WinGet.Configuration.WinGetConfigModel]$installerModel = [PSADTNXT.WinGet.Configuration.WinGetConfigModel]::Create($installerManifest.FullName)

			# Test if the current device meets the minimum OS version requirement specified in the manifest, if any.
			[System.Version]$minimumOSVersion = $null
			if (-not [System.String]::IsNullOrWhiteSpace($installerModel.MinimumOSVersion) -and
				[System.Version]::TryParse($installerModel.MinimumOSVersion, [ref]$minimumOSVersion) -and
				[PSADT.DeviceManagement.OperatingSystemInfo]::Current.Version -lt $minimumOSVersion
			) {
				[System.Collections.Hashtable]$errorParams = @{
					Exception         = [System.InvalidOperationException]::new("The application requires a minimum OS version of [$($installerModel.MinimumOSVersion)], but the device is running [$([PSADT.DeviceManagement.OperatingSystemInfo]::Current.Version)].")
					Category          = [System.Management.Automation.ErrorCategory]::InvalidOperation
					ErrorId           = 'MinimumOSVersionNotMet'
					RecommendedAction = 'Use a compatible device or application version.'
					TargetObject      = $installerModel
				}
				throw (New-ADTErrorRecord @errorParams)
			}

			Set-NXTWinGetInstallArgument -ADTSession $adtSession -Model $installerModel
			Register-NXTWinGetCallback

			# Create detection criteria base on manifest information
			# Set detection criteria if the installer type is detectable in an application store
			if (($adtSession.NXT.Detection.Enabled = Test-NXTDetectableApplication -DeploymentMethod $adtSession.NXT.Install.Method)) {
				[PSADTNXT.Application.NxtApplicationCriteria]$manifestCriteria = ConvertTo-NXTDetectionCriteria -Model $installerModel -DeploymentMethod $adtSession.NXT.Install.Method

				# The version of the manifest is often less precise than the registered one (e.g. '8.20.1' and '8.20.1.4711'), so only compare what it specifies
				$adtSession.NXT.Detection.VersionMatchMode = [PSADTNXT.Application.VersionMatchMode]::TargetPrecision

				# Like WinGet, use the DisplayVersion of the manifest as the expected installed version, if all entries agree on one version.
				[PSADTNXT.Application.NxtVersion[]]$displayVersions = @(
					foreach ($entry in $installerModel.AppsAndFeaturesEntries) {
						[PSADTNXT.Application.NxtVersion]$version = $null
						if (-not [System.String]::IsNullOrWhiteSpace($entry.DisplayVersion) -and [PSADTNXT.Application.NxtVersion]::TryParse($entry.DisplayVersion, [ref]$version)) {
							$version
						}
					}
				)
				if ($displayVersions.Count -gt 0 -and -not ($displayVersions | & { process { if (-not $displayVersions[0].Equals($_)) { $_ } } })) {
					Write-ADTLogEntry -Message "Using the WinGet manifest display version [$($displayVersions[0])] as detection target version."
					$adtSession.NXT.Detection.TargetVersion = $displayVersions[0]
				}
				elseif ($displayVersions.Count -gt 0) {
					Write-ADTLogEntry -Message "The WinGet manifest defines different display versions [$([System.String]::Join(', ', $displayVersions))]. Keeping the configured detection target version [$($adtSession.NXT.Detection.TargetVersion)]."
				}

				[PSADTNXT.Application.NxtApplicationCriteria]$currentCriteria = $manifestCriteria
				if ($adtSession.NXT.Install.Method -eq [PSADTNXT.Deployment.DeploymentMethod]::AppX) {
					# AppX packages are always identified by their family name, so the default detection is sufficient
					$adtSession.NXT.Detection.Criteria = $manifestCriteria
				}
				else {
					# Without criteria, the toolkit relies on the custom detection status, which is set by the deployment hooks of this module
					$adtSession.NXT.Detection.Criteria = $null
					[PSADT.Types.InstalledApplication]$recordedApplication = Import-NXTWinGetCorrelation -ADTSession $adtSession
					[PSADTNXT.WinGet.Correlation.NxtDetectionState]$state = [PSADTNXT.WinGet.Correlation.NxtDetectionState]::new(
						[PSADTNXT.WinGet.Correlation.NxtApplicationCorrelator]::new($installerModel, $manifestCriteria, $recordedApplication)
					)
					if ($recordedApplication) {
						$state.ApplicationCriteria = [PSADTNXT.Application.NxtApplicationCriteria]::new($recordedApplication.Store, $recordedApplication.PSChildName)
					}
					$currentCriteria = $state.CurrentCriteria
					$adtSession.NXT.Variables[$script:DetectionVariableName] = $state
				}

				# Like WinGet, uninstall the detected application: an empty target resolves the target and arguments from the detected application.
				# The uninstaller may differ from the installer, so the method is resolved from the installed application, if there is exactly one.
				[System.Collections.Hashtable]$uninstallMethodParams = @{ Model = $installerModel }
				[PSADT.Types.InstalledApplication[]]$installedApplications = @(Get-NXTApplication -Criteria $currentCriteria)
				if ($installedApplications.Length -eq 1) {
					$uninstallMethodParams['Application'] = $installedApplications[0]
				}
				$adtSession.NXT.Uninstall.Method = Get-NXTUninstallMethod @uninstallMethodParams
				$adtSession.NXT.Uninstall.Target = [System.String]::Empty
				$adtSession.NXT.Uninstall.Arguments = [System.String]::Empty
				$adtSession.NXT.Uninstall.Defaults = $true
			}
			else {
				# The application is not registered in an application store, so there is nothing to detect.
				# The criteria of the package configuration have to be removed as well, because they are validated even if the detection is disabled.
				$adtSession.NXT.Detection.Criteria = $null
				$adtSession.NXT.SoftMigration.Enabled = $false

				# Portable applications: the package configuration provides the executable as target, but the Copy method expects the destination directory
				if ($adtSession.NXT.Install.Method -eq [PSADTNXT.Deployment.DeploymentMethod]::Copy) {
					if (-not $adtSession.NXT.InstallLocation) {
						[System.Collections.Hashtable]$errorParams = @{
							Exception         = [System.InvalidOperationException]::new('A portable application requires an install location to be copied to.')
							Category          = [System.Management.Automation.ErrorCategory]::InvalidData
							ErrorId           = 'InstallLocationNotSpecified'
							RecommendedAction = 'Specify the InstallLocation in the package configuration.'
							TargetObject      = $installerModel
						}
						throw (New-ADTErrorRecord @errorParams)
					}

					$adtSession.NXT.Install.Target = $adtSession.NXT.InstallLocation.FullName
					$adtSession.NXT.Uninstall.Method = [PSADTNXT.Deployment.DeploymentMethod]::Copy
					$adtSession.NXT.Uninstall.Target = $adtSession.NXT.InstallLocation.FullName
				}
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
