function Start-NXTClosedProcess {
	<#
	.SYNOPSIS
	Helper function to reopen closed processes that were previously closed by the Show-NXTInstallationWelcome.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Internal function, no ShouldProcess required')]
	[CmdletBinding()]
	param (
		[ValidateNotNull()]
		[PSADTNXT.Foundation.NxtDeploymentSession]
		$ADTSession = (Get-ADTSession)
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			if ($ADTSession.NXT.DeploymentType.IsUninstall) { return }

			if ($ADTSession.GetDeploymentStatus() -ne [PSADT.Module.DeploymentStatus]::Complete) {
				if ($ADTSession.NXT.ClosedProcesses) {
					Write-ADTLogEntry -Severity Warning -Message 'Skipping start of closed apps, as the deployment status prevented it.'
				}
				return
			}

			$ADTSession.NXT.ClosedProcesses | & {
				process {
					[System.Security.Principal.NTAccount]$username = $_.User.NTAccount
					try {
						if (-not [System.IO.File]::Exists($_.FilePath)) {
							Write-ADTLogEntry -Severity Warning -Message "The executable of the previously closed executable [$($_.FilePath)] does no longer exist. Skipping re-open."
							return
						}

						[System.Collections.Hashtable]$startParams = @{
							FilePath    = $_.FilePath
							NoWait      = $true
							PassThru    = $true
							ErrorAction = [System.Management.Automation.ActionPreference]::Stop
						}
						if ($_.User.SID -ne [PSADT.AccountManagement.AccountUtilities]::CallerSid) {
							$startParams['RunAsActiveUser'] = $_.User
							if ($_.AsAdmin) {
								$startParams['UseHighestAvailableToken'] = $true
							}
						}
						# The deployment runs as the process owner instead of SYSTEM. Without this, the process would inherit the elevation of the deployment.
						elseif (-not $_.AsAdmin -and [PSADTNXT.ProcessManagement.NxtProcessSecurity]::HasUnelevatedShell()) {
							$startParams['UseUnelevatedToken'] = $true
						}
						if (-not [System.String]::IsNullOrWhiteSpace($_.Arguments)) {
							$startParams['SecureArgumentList'] = $true
							$startParams['ArgumentList'] = $_.Arguments
						}
						if ($_.WorkingDirectory) {
							$startParams['WorkingDirectory'] = $_.WorkingDirectory.FullName
						}

						[PSADT.ProcessManagement.ProcessHandle]$processHandle = Start-ADTProcess @startParams

						# UseHighestAvailableToken silently falls back to the user's regular token if no linked admin token is available.
						# Verify the outcome so a relaunch without elevation is traceable in the log.
						if ($_.AsAdmin) {
							try {
								if ([PSADTNXT.Extensions.NxtProcessExtensions]::IsElevated($processHandle.Process)) {
									Write-ADTLogEntry -Message "Reopened process [$($startParams.FilePath)] for user [$username] with elevated rights." -DebugMessage
								}
								else {
									Write-ADTLogEntry -Severity Warning -Message "Process [$($startParams.FilePath)] was elevated before it was closed, but was reopened without elevation for user [$username] as no administrative token was available."
								}
							}
							catch {
								Write-ADTLogEntry -Message "Could not verify the elevation state of the reopened process [$($startParams.FilePath)]. It might have exited already. Error: $($_.Exception.Message)" -DebugMessage
							}
						}
					}
					catch {
						Write-ADTLogEntry -Severity Error -Message "Failed to reopen process [$($startParams.FilePath)] for user [$username]. Error: $($_.Exception.Message)"
					}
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
