function Set-NXTWinGetInstallArgument {
	<#
	.SYNOPSIS
	Sets the install arguments of the session based on the installer switches of the WinGet manifest.
	.DESCRIPTION
	Like in WinGet, each switch that is not defined by the manifest is replaced by the WinGet default of the install method, if there is one.
	The default and log arguments of the toolkit configuration are not used, except for the log of MSI, which cannot be disabled.
	The install arguments of the package configuration are ignored. Only the WinGet manifest defines the arguments.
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
			if ($null -eq $install.Method -or
				$install.Method -in @([PSADTNXT.Deployment.DeploymentMethod]::AppX, [PSADTNXT.Deployment.DeploymentMethod]::Copy)
			) {
				return
			}

			if (-not [System.String]::IsNullOrWhiteSpace($install.Arguments)) {
				Write-ADTLogEntry -Severity Warning -Message "Ignoring the install arguments [$($install.Arguments)] of the package configuration, as the WinGet manifest defines the arguments."
			}

			[System.String]$logName = if ([System.String]::IsNullOrWhiteSpace($install.LogName)) { "$($ADTSession.AppName).$((Get-ADTEnvironmentTable).DeploymentTimestamp)_Install.log" } else { $install.LogName }
			[PSADTNXT.WinGet.Configuration.InstallerSwitchesModel]$switches = if ($Model.InstallerSwitches) { $Model.InstallerSwitches } else { [PSADTNXT.WinGet.Configuration.InstallerSwitchesModel]::new() }
			[PSADTNXT.WinGet.Configuration.InstallerSwitchesModel]$defaultSwitches = [PSADTNXT.WinGet.Configuration.DefaultInstallerSwitches]::Create($install.Method)
			[PSADTNXT.WinGet.Configuration.NxtInstallArguments]$arguments = [PSADTNXT.WinGet.Configuration.NxtInstallArguments]::new($switches, $defaultSwitches, $ADTSession.IsSilent())
			$arguments.LogPath = [System.IO.Path]::Combine($ADTSession.LogPath, [PSADTNXT.Extensions.NxtStringExtensions]::ToFileNameCompatible($logName, $true, '_'))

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
				if (-not $arguments.HasInstallLocationSwitch) {
					Write-ADTLogEntry -Severity Warning -Message 'The installer requires an install location, but the WinGet manifest does not define the switch to set it.'
				}
			}

			if (-not $arguments.HasSilentSwitches) {
				Write-ADTLogEntry -Severity Warning -Message 'The WinGet manifest does not define switches for a silent installation. The installer may wait for user input.'
			}

			$install.Defaults = $false
			$install.NoLog = $install.Method -ne [PSADTNXT.Deployment.DeploymentMethod]::MSI
			$install.Arguments = $arguments.GetArguments($false)
			$ADTSession.NXT.Variables[$script:InstallArgumentsVariableName] = $arguments
			Write-ADTLogEntry -Message "Using the install arguments [$($install.Arguments)] based on the WinGet manifest."
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
