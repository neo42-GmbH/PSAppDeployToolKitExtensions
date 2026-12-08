function Open-NXTSession {
	<#
	.SYNOPSIS
	This function is called upon every call of the Open-ADTSession function.
	It initialized session related objects and variables.
	#>
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			# Obtain the current deployment session and configuration.
			[PSADT.Module.DeploymentSession]$adtSession = Get-ADTSession
			[System.Collections.Hashtable]$adtConfig = Get-ADTConfig
			[PSADT.DeviceManagement.OperatingSystemInfo]$osInfo = Get-ADTOperatingSystemInfo

			# We only support the NxtDeploymentSession class
			if ($adtSession -isnot [PSADTNXT.Foundation.NxtDeploymentSession] -or -not $adtConfig.ContainsKey('NXT')) {
				Write-ADTLogEntry -Severity Warning -Message 'Either the current session type is not [NxtDeploymentSession] or the NXT config is not available. Skipping [Neo42.Extension] session initialization.'
				return
			}

			# Make sure to inform about unsigned scripts
			if ($adtSession.NXT.DeploymentType.IsMachinePart -and
				(Get-AuthenticodeSignature -FilePath $adtSession.NXT.DeployAppScript.FullName).Status -ne [System.Management.Automation.SignatureStatus]::Valid
			) {
				Write-ADTLogEntry -Severity Warning -Message "The script [$($adtSession.NXT.DeployAppScript.FullName)] is not signed or trusted. Running untrusted code is not recommended and may be blocked by security policies."
			}

			# Validate the package architecture against the operating system architecture
			if (($adtSession.AppArch -like '*64' -and -not [System.Environment]::Is64BitOperatingSystem) -or
				($adtSession.AppArch -like 'ARM*' -and $osInfo.Architecture -notin @([System.Runtime.InteropServices.Architecture]::Arm, [System.Runtime.InteropServices.Architecture]::Arm64))
			) {
				[System.Collections.Hashtable]$errorParams = @{
					Exception = [System.InvalidOperationException]::new("A [$($adtSession.AppArch)] package is not compatible with a [$($osInfo.Architecture)] operating system.")
					Category  = [System.Management.Automation.ErrorCategory]::DeviceError
					ErrorId   = 'IncompatibleHost'
				}
				throw (New-ADTErrorRecord @errorParams)
			}

			# Apply the PowerShell variables to the caller environment
			$adtSession.NXT.DeployAppScriptSessionState.PSVariable.Set('ErrorActionPreference', [System.Management.Automation.ActionPreference]$adtConfig['NXT']['PowerShell']['ErrorActionPreference'])
			$adtSession.NXT.DeployAppScriptSessionState.PSVariable.Set('VerbosePreference', [System.Management.Automation.ActionPreference]$adtConfig['NXT']['PowerShell']['VerbosePreference'])
			$adtSession.NXT.DeployAppScriptSessionState.PSVariable.Set('ProgressPreference', [System.Management.Automation.ActionPreference]$adtConfig['NXT']['PowerShell']['ProgressPreference'])
			$adtSession.NXT.DeployAppScriptSessionState.PSVariable.Set('OutputEncoding', [PSADTNXT.Text.NxtEncoding]::GetEncoding($adtConfig['NXT']['PowerShell']['OutputEncoding']))

			# Apply the defined strict mode
			if (-not [System.String]::IsNullOrWhiteSpace($adtConfig['NXT']['PowerShell']['StrictModeVersion'])) {
				$null = $ExecutionContext.InvokeCommand.InvokeScript(
					$adtSession.NXT.DeployAppScriptSessionState,
					{ . $args[0] -Version $args[1] -ErrorAction Stop }.Ast.GetScriptBlock(),
					$script:CommandTable.'Set-StrictMode',
					$adtConfig['NXT']['PowerShell']['StrictModeVersion']
				)
			}

			# Apply the PowerShell process execution policy to the whole execution environment
			[Microsoft.PowerShell.ExecutionPolicy]$configExecPolicy = $adtConfig['NXT']['PowerShell']['ExecutionPolicy']
			[System.Environment]::SetEnvironmentVariable('PSExecutionPolicyPreference', $configExecPolicy, [System.EnvironmentVariableTarget]::Process)
			if (([Microsoft.PowerShell.ExecutionPolicy]$activeExecPolicy = Get-ExecutionPolicy) -ne $configExecPolicy) {
				Write-ADTLogEntry -Severity Warning -Message "The policy based ExecutionPolicy [$activeExecPolicy] takes precedence over the toolkit configured [$configExecPolicy] value."
			}

			# Copy MSI parameters into NXT installer block for easier access. Make it unlinked to not overwrite the toolkit configuration
			$adtConfig['NXT']['Deployment']['MSI'] = [System.Collections.Hashtable]::new($adtConfig['MSI'], [System.StringComparer]::OrdinalIgnoreCase)

			# Remove user environment variables if not a user deployment
			if ($adtSession.NXT.DeploymentType.IsMachinePart) { Clear-NXTUserEnvironmentVariable }

			# Apply config overrides from setup config to the toolkit config. Notifications are only shown by the machine part to prevent duplicates.
			if ($adtSession.NXT.DeploymentType.IsUserPart) {
				$adtConfig['UI']['BalloonNotifications'] = $false
			}
			elseif ($adtSession.NXT.SetupCfg['Options']['ShowBalloonNotifications'] -eq '1') {
				$adtConfig['UI']['BalloonNotifications'] = $true
			}
			elseif ($adtSession.NXT.SetupCfg['Options']['ShowBalloonNotifications'] -eq '0') {
				$adtConfig['UI']['BalloonNotifications'] = $false
			}

			# Extend requirements list with external package requirements
			[System.IO.FileInfo]$packageRequirementsConfig = [System.IO.Path]::Combine($adtSession.NXT.DeployAppScript.Directory.FullName, 'neo42PackageRequirements.json')
			if ($packageRequirementsConfig.Exists) {
				Write-ADTLogEntry -Message 'Additional package requirements configuration found. Importing and adding to session requirements.'
				$adtSession.NXT.Requirements.AddRange([PSADTNXT.Deployment.NxtRequirement[]]@(Import-NXTPackageRequirement -Path $packageRequirementsConfig))
			}
			else {
				Write-ADTLogEntry -Message 'No additional package requirements configuration found.' -DebugMessage
			}

			# Update the deployment status one can evaluate for debugging purposes.
			# Fail soft, as the detection criteria may still be altered in the CustomBegin hook.
			try {
				Update-NXTDetectionStatus -ADTSession $adtSession -ErrorAction SilentlyContinue
			}
			catch {
				Write-ADTLogEntry -Severity Warning -Message "Initial detection status could not be determined. The detection will be re-evaluated during the deployment. Error: [$($_.FullyQualifiedErrorId)]"
			}
		}
		catch {
			Write-ADTLogEntry -Severity Error -Message (Resolve-ADTErrorRecord -ErrorRecord $_)
			$adtSession.NXT.ErrorMessage = $_.Exception.Message
			$adtSession.NXT.ErrorPhase = $adtSession.InstallPhase
			Close-ADTSession -ExitCode 60008
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
