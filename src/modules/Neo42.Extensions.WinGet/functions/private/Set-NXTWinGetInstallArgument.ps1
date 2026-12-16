function Set-NXTWinGetInstallArgument {
	<#
	.SYNOPSIS
	Sets the install arguments of the session based on the installer switches of the WinGet manifest.
	.DESCRIPTION
	The arguments of the package configuration take precedence:
	- If they replace the default arguments, the manifest is ignored.
	- If they are added to the default arguments, they are added to the switches of the manifest as well.
	The install location of the package configuration is only passed to the installer, if the manifest requires one.
	The result is stored in the session, as the switches for an upgrade can only be added right before the installation.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'This is an internal function.')]
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[ValidateNotNull()]
		[PSADTNXT.Foundation.NxtDeploymentSession]
		$ADTSession,
		[Parameter(Mandatory)]
		[ValidateNotNull()]
		[PSADTNXT.WinGet.Configuration.WinGetConfigModel]
		$Model
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			$null = $ADTSession.NXT.Variables.Remove($script:InstallArgumentsVariableName)
			[PSADTNXT.Deployment.NxtInstallationInstructions]$install = $ADTSession.NXT.Install

			# AppX and Copy do not start the installer of the manifest, so there is nothing to pass the switches to
			if ((-not $Model.InstallerSwitches -and -not $Model.InstallLocationRequired) -or
				$null -eq $install.Method -or
				$install.Method -in @([PSADTNXT.Deployment.DeploymentMethod]::AppX, [PSADTNXT.Deployment.DeploymentMethod]::Copy)
			) {
				return
			}

			if (-not $install.Defaults -and -not [System.String]::IsNullOrWhiteSpace($install.Arguments)) {
				Write-ADTLogEntry -Message 'The package configuration defines the install arguments. Ignoring the installer switches of the WinGet manifest.'
				return
			}

			[System.String]$logName = if ([System.String]::IsNullOrWhiteSpace($install.LogName)) { "$($ADTSession.AppName).$((Get-ADTEnvironmentTable).DeploymentTimestamp)_Install.log" } else { $install.LogName }
			[PSADTNXT.WinGet.Configuration.InstallerSwitchesModel]$switches = if ($Model.InstallerSwitches) { $Model.InstallerSwitches } else { [PSADTNXT.WinGet.Configuration.InstallerSwitchesModel]::new() }
			[PSADTNXT.WinGet.Configuration.NxtInstallArguments]$arguments = [PSADTNXT.WinGet.Configuration.NxtInstallArguments]::new($switches, $ADTSession.IsSilent())
			$arguments.PackageArguments = $install.Arguments
			$arguments.LogPath = [System.IO.Path]::Combine($ADTSession.LogPath, [PSADTNXT.Extensions.NxtStringExtensions]::ToFileNameCompatible($logName, $true, '_'))
			# The toolkit adds its own log switch for these methods
			$arguments.UseLogSwitch = $install.Method -notin @(
				[PSADTNXT.Deployment.DeploymentMethod]::MSI,
				[PSADTNXT.Deployment.DeploymentMethod]::Burn,
				[PSADTNXT.Deployment.DeploymentMethod]::InnoSetup
			)

			if ($Model.InstallLocationRequired) {
				if (-not $ADTSession.NXT.InstallLocation) {
					[System.Collections.Hashtable]$errorParams = @{
						Exception         = [System.InvalidOperationException]::new('The installer requires an install location.')
						Category          = [System.Management.Automation.ErrorCategory]::InvalidData
						ErrorId           = 'InstallLocationNotSpecified'
						RecommendedAction = 'Specify the InstallLocation in the package configuration.'
						TargetObject      = $Model
					}
					throw (New-ADTErrorRecord @errorParams)
				}

				$arguments.InstallLocation = $ADTSession.NXT.InstallLocation.FullName
				# Like WinGet, use the common switch of the installer type if the manifest does not define one
				$arguments.DefaultInstallLocationSwitch = switch ($install.Method) {
					([PSADTNXT.Deployment.DeploymentMethod]::MSI) { 'TARGETDIR="<INSTALLPATH>"' }
					([PSADTNXT.Deployment.DeploymentMethod]::Burn) { 'TARGETDIR="<INSTALLPATH>"' }
					([PSADTNXT.Deployment.DeploymentMethod]::InnoSetup) { '/DIR="<INSTALLPATH>"' }
					([PSADTNXT.Deployment.DeploymentMethod]::Nullsoft) { '/D=<INSTALLPATH>' }
				}
				if (-not $switches.InstallLocation -and -not $arguments.DefaultInstallLocationSwitch) {
					Write-ADTLogEntry -Severity Warning -Message 'The installer requires an install location, but the WinGet manifest does not define the switch to set it.'
				}
			}

			if ($arguments.ReplacesDefaults) { $install.Defaults = $false }
			$install.Arguments = $arguments.GetArguments($false)
			$ADTSession.NXT.Variables[$script:InstallArgumentsVariableName] = $arguments
			Write-ADTLogEntry -Message "Using the install arguments [$($install.Arguments)] based on the installer switches of the WinGet manifest$(if ($install.Defaults) { ' in addition to the default arguments of the install method' })."
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
