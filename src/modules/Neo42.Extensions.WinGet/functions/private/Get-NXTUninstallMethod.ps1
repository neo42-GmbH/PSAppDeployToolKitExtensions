function Get-NXTUninstallMethod {
	<#
	.SYNOPSIS
	Gets the deployment method to uninstall the application with.
	.DESCRIPTION
	Like WinGet, the uninstaller is determined by the installed application rather than the installer, as both may differ (e.g. an EXE installer that installs an MSI).
	The method is resolved in the following order:
	1. The installed application, if its type can be identified (MSI, AppX, Burn, Inno Setup, Nullsoft).
	2. The installer type of the AppsAndFeatures entries in the WinGet manifest, if all entries agree on one type.
	3. Setup, which uses the registered uninstall string as it is.
	Installers like Nullsoft, Inno Setup or BitRock run a script that may register any uninstaller (e.g. a regsvr32.exe call), so their method is not used as fallback.
	.PARAMETER Model
	The WinGet manifest model.
	.PARAMETER DeploymentMethod
	The deployment method of the installer.
	.PARAMETER Application
	The installed application, if it was detected.
	#>
	[OutputType([PSADTNXT.Deployment.DeploymentMethod])]
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[PSADTNXT.WinGet.Configuration.WinGetConfigModel]
		$Model,
		[AllowNull()]
		[PSADT.Types.InstalledApplication]
		$Application
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			# The installed application is the most reliable source, if its type can be identified
			if ($Application) {
				[System.Nullable[PSADTNXT.Deployment.DeploymentMethod]]$applicationMethod = if ($Application.WindowsInstaller) {
					[PSADTNXT.Deployment.DeploymentMethod]::MSI
				}
				elseif ($Application.Store -eq [PSADTNXT.Application.ApplicationStore]::AppX) {
					[PSADTNXT.Deployment.DeploymentMethod]::AppX
				}
				elseif ($Application.BurnInstaller) {
					[PSADTNXT.Deployment.DeploymentMethod]::Burn
				}
				elseif ($Application.InnoSetupInstaller) {
					[PSADTNXT.Deployment.DeploymentMethod]::InnoSetup
				}
				elseif ($Application.NullsoftInstaller) {
					[PSADTNXT.Deployment.DeploymentMethod]::Nullsoft
				}

				if ($null -ne $applicationMethod) {
					Write-ADTLogEntry -Message "Using the [$applicationMethod] uninstall method based on the installed application [$($Application.DisplayName)]."
					return $applicationMethod
				}
			}

			# The manifest declares the installer type of the AppsAndFeatures entries, if it differs from the installer
			[System.Collections.Generic.HashSet[PSADTNXT.Deployment.DeploymentMethod]]$entryMethods = [System.Collections.Generic.HashSet[PSADTNXT.Deployment.DeploymentMethod]]::new()
			foreach ($entry in $Model.AppsAndFeaturesEntries) {
				if ($null -ne $entry.InstallerType) {
					$null = $entryMethods.Add([PSADTNXT.WinGet.Configuration.InstallerTypeExtensions]::ToDeploymentMethod($entry.InstallerType))
				}
			}
			if ($entryMethods.Count -eq 1 -and
				([PSADTNXT.Deployment.DeploymentMethod]$entryMethod = $entryMethods | Select-Object -First 1) -ne [PSADTNXT.Deployment.DeploymentMethod]::Copy
			) {
				Write-ADTLogEntry -Message "Using the [$entryMethod] uninstall method based on the installer type of the WinGet manifest entries."
				return $entryMethod
			}

			Write-ADTLogEntry -Message 'The uninstall method could not be identified. Using the [Setup] method.'
			return [PSADTNXT.Deployment.DeploymentMethod]::Setup
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
