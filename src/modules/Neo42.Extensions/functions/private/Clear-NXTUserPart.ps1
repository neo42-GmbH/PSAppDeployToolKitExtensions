function Clear-NXTUserPart {
	<#
	.SYNOPSIS
	Purges the active setup keys of the install and uninstall user part, so the user part is rerun for all users on the next registration.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'This is an internal function.')]
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[PSADTNXT.Foundation.NxtDeploymentSession]
		$ADTSession
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			# Set-ADTActiveSetup fails to bind an empty user profile list when purging, so skip the purge if there are no user profiles.
			if (-not (Get-ADTUserProfiles -ExcludeDefaultUser -InformationAction SilentlyContinue)) {
				Write-ADTLogEntry -Message 'No user profiles found on the system. Skipping purge of active setup keys.' -DebugMessage
				return
			}

			[System.String]$activeSetupSubKey = 'SOFTWARE\Microsoft\Active Setup\Installed Components'
			[System.String]$installKeyName = $ADTSession.NXT.Package.GUID
			[System.String]$uninstallKeyName = $installKeyName + '.uninstall'
			[Microsoft.Win32.RegistryKey]$localMachineKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)

			foreach ($keyName in @($installKeyName, $uninstallKeyName)) {
				if (-not ([Microsoft.Win32.RegistryKey]$activeSetupKey = $localMachineKey.OpenSubKey([System.IO.Path]::Combine($activeSetupSubKey, $keyName)))) {
					Write-ADTLogEntry -Message "No previous active setup key [$keyName] found. Skipping purge." -DebugMessage
					continue
				}
				$activeSetupKey.Close()

				Write-ADTLogEntry -Message "Found previous active setup key [$keyName]. Purging previous key."
				Set-ADTActiveSetup -PurgeActiveSetupKey -Key $keyName
			}

			$localMachineKey.Close()
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
