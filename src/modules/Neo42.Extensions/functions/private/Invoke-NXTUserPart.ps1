function Invoke-NXTUserPart {
	<#
	.SYNOPSIS
	Handles the user part of the NXT deployment.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Internal function, no ShouldProcess required')]
	[OutputType([PSADT.ProcessManagement.ProcessResult])]
	[CmdletBinding()]
	param (
		[ValidateNotNull()]
		[PSADTNXT.Foundation.NxtDeploymentSession]
		$ADTSession = (Get-ADTSession)
	)

	try {
		# Determine some variables for the user part.
		[System.Collections.Hashtable]$adtConfig = Get-ADTConfig
		[System.String]$installKeyName = $ADTSession.NXT.Package.GUID
		[System.String]$uninstallKeyName = $installKeyName + '.uninstall'
		[System.String]$currentKeyName = if ($ADTSession.NXT.DeploymentType.IsInstall) { $installKeyName } else { $uninstallKeyName }
		[System.String]$activeSetupSubKey = 'SOFTWARE\Microsoft\Active Setup\Installed Components'
		[Microsoft.Win32.RegistryKey]$localMachineKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
		[Microsoft.Win32.RegistryKey]$usersKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::Users, [Microsoft.Win32.RegistryView]::Registry64)

		# Test if the user part is configured for the current deployment type.
		if (($ADTSession.NXT.DeploymentType.IsInstall -and -not $ADTSession.NXT.Install.UserPart) -or
			($ADTSession.NXT.DeploymentType.IsUninstall -and -not $ADTSession.NXT.Uninstall.UserPart)
		) {
			Write-ADTLogEntry -Message "User part is not configured for [$($ADTSession.DeploymentType)]. Skipping user part execution." -DebugMessage
			return
		}
		elseif (-not $ADTSession.NXT.Package.Register -or -not $ADTSession.NXT.Package.Directory.Exists) {
			Write-ADTLogEntry -Severity Warning -Message 'User part execution is skipped as the package has not been cached.'
			return
		}

		# Check if the terminal server limitation is active
		if ((Get-ADTOperatingSystemInfo).IsTerminalServer -and
			$false -eq $adtConfig['NXT']['Toolkit']['UserPartOnTerminalServer']
		) {
			Write-ADTLogEntry -Severity Warning -Message 'A user part was configured for this package, but the current system is a terminal server and user parts on terminal servers are disabled by configuration.'
			return
		}

		# Register the active setup keys for the user part.
		Write-ADTLogEntry -Message "Registering system active setup key [$currentKeyName]."
		[System.String]$binary, [System.String]$invokeArgs = Resolve-NXTDeployString -Root "$($ADTSession.NXT.Package.Directory.FullName)\neo42-Install" -BinarySeparate -PreferExecutable -Arguments @{
			DeploymentType   = if ($ADTSession.NXT.DeploymentType.IsInstall) { [PSADTNXT.Deployment.NxtDeploymentType]::TriggerInstallUserPart } else { [PSADTNXT.Deployment.NxtDeploymentType]::TriggerUninstallUserPart }
			DeploymentSystem = $ADTSession.NXT.DeploymentSystem
		}
		Set-ADTActiveSetup -StubExePath $binary -Key $currentKeyName -Description $ADTSession.InstallTitle -Version $ADTSession.NXT.UserPartRevision -NoExecuteForCurrentUser -Arguments $invokeArgs

		# Run the user part once per logged on user. Disconnected sessions can run processes too, but active sessions are preferred.
		Write-ADTLogEntry -Message 'Querying logged on users.' -DebugMessage
		[System.Collections.Generic.HashSet[System.String]]$seenSids = [System.Collections.Generic.HashSet[System.String]]::new()
		[PSADT.TerminalServices.SessionInfo[]]$users = Get-ADTLoggedOnUser -InformationAction SilentlyContinue |
			Sort-Object -Property IsActiveUserSession, LogonTime -Descending |
			& { process { if ($_.IsValidUserSession -and $seenSids.Add($_.SID.Value)) { $_ } } }
		if (-not $users) {
			Write-ADTLogEntry -Message 'No users are logged on. Skipping user part execution.'
			return
		}

		[System.Collections.Generic.Dictionary[PSADT.TerminalServices.SessionInfo, PSADT.ProcessManagement.ProcessHandle]]$processes = [System.Collections.Generic.Dictionary[PSADT.TerminalServices.SessionInfo, PSADT.ProcessManagement.ProcessHandle]]::new()
		[Microsoft.Win32.RegistryKey]$activeSetupKey = $localMachineKey.OpenSubKey([System.IO.Path]::Combine($activeSetupSubKey, $currentKeyName))
		[System.String]$userPartRevision = $activeSetupKey.GetValue('Version')
		[System.String]$stubPath = $activeSetupKey.GetValue('StubPath')
		$activeSetupKey.Close()

		# The user part inherits the deploy mode of the machine part, so it may show its own UIs unless the machine part is silent.
		# Default deployment UIs (e.g. notifications) are only shown by the machine part, see Open-NXTSession and Close-NXTSession.
		[System.String]$binary, [System.String]$invokeArgs = Resolve-NXTDeployString -Root "$($ADTSession.NXT.Package.Directory.FullName)\neo42-Install" -BinarySeparate -Arguments @{
			DeploymentType   = if ($ADTSession.NXT.DeploymentType.IsInstall) { [PSADTNXT.Deployment.NxtDeploymentType]::InstallUserPart } else { [PSADTNXT.Deployment.NxtDeploymentType]::UninstallUserPart }
			DeployMode       = $ADTSession.DeployMode
			DeploymentSystem = $ADTSession.NXT.DeploymentSystem
		}
		foreach ($user in $users) {
			Write-ADTLogEntry -Message "Starting user part for [$($user.NTAccount)] in session [$($user.SessionId)] with state [$($user.ConnectState)]."
			try {
				[System.Collections.Hashtable]$startParams = @{
					FilePath     = $binary
					ArgumentList = $invokeArgs
					WindowStyle  = [System.Diagnostics.ProcessWindowStyle]::Hidden
					NoWait       = $true
					PassThru     = $true
					ErrorAction  = [System.Management.Automation.ActionPreference]::Stop
				}
				if ($user.SID -ne [PSADT.AccountManagement.AccountUtilities]::CallerSid) {
					$startParams['RunAsActiveUser'] = $user.ToRunAsActiveUser()
				}
				# The deployment runs as this user instead of SYSTEM. Prefer an unelevated user part, which requires an unelevated shell to get the token from.
				elseif ([PSADTNXT.ProcessManagement.NxtProcessSecurity]::HasUnelevatedShell()) {
					$startParams['UseUnelevatedToken'] = $true
				}
				else {
					Write-ADTLogEntry -Severity Warning -Message "No unelevated shell is available for [$($user.NTAccount)]. Starting user part with the rights of the current process."
				}
				$processes[$user] = Start-ADTProcess @startParams
			}
			catch {
				# Do not register the user's active setup key, so active setup runs the user part on the next logon.
				Write-ADTLogEntry -Severity Warning -Message "Failed to start user part for [$($user.NTAccount)]. It will run through active setup on the next logon. $($_.Exception.Message)"
				continue
			}

			Write-ADTLogEntry -Message "Registering active setup status for user [$($user.NTAccount)]." -DebugMessage
			[Microsoft.Win32.RegistryKey]$userKey = $usersKey.CreateSubKey([System.IO.Path]::Combine($user.SID, $activeSetupSubKey, $currentKeyName))
			$userKey.SetValue('Version', $userPartRevision, [Microsoft.Win32.RegistryValueKind]::String)
			$userKey.SetValue('StubPath', $stubPath, [Microsoft.Win32.RegistryValueKind]::String)
			$userKey.Close()
		}

		# Evaluate the user part processes if any were started.
		Write-ADTLogEntry -Message "Waiting for [$($processes.Count)] user part process(es) to finish."
		foreach ($userProcessPair in $processes.GetEnumerator()) {
			[System.String]$userName = $userProcessPair.Key.NTAccount.ToString()
			[PSADT.ProcessManagement.ProcessResult]$result = $userProcessPair.Value.Task.GetAwaiter().GetResult()
			$ADTSession.NXT.ProcessResults.Add($result)

			[System.Boolean]$isSuccessCode = $ADTSession.AppSuccessExitCodes.Contains($result.ExitCode)
			[System.Boolean]$isRestartCode = $ADTSession.AppRebootExitCodes.Contains($result.ExitCode)
			[System.Boolean]$isFailureCode = -not $isSuccessCode -and -not $isRestartCode
			if ($isFailureCode) {
				Write-ADTLogEntry -Severity Error -Message "User part failed for [$userName] with exit code [$($result.ExitCode)]."
			}
			elseif ($isRestartCode) {
				Write-ADTLogEntry -Severity Warning -Message "User part requires a reboot for [$userName] with exit code [$($result.ExitCode)]."
			}
			else {
				Write-ADTLogEntry -Severity Success -Message "User part completed successfully for [$userName] with exit code [$($result.ExitCode)]."
			}
		}

		$localMachineKey.Close()
		$usersKey.Close()

		Write-ADTLogEntry -Message 'User part execution completed.'
	}
	catch {
		Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
	}
}
