function Close-NXTSession {
	<#
	.SYNOPSIS
	This function is invoked at the end of every Close-ADTSession call.
	It will handle all post installation tasks and cleanup operations.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseCompatibleTypes', '', Justification = 'The offending type is imported by the PSADT module.')]
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			# Obtain the current deployment session and configuration.
			[PSADT.Module.DeploymentSession]$adtSession = Get-ADTSession
			[System.Collections.Hashtable]$adtStrings = Get-ADTStringTable
			[System.Collections.Hashtable]$adtConfig = Get-ADTConfig

			# Only continue if the current session is a neo42 deployment session
			if ($adtSession -isnot [PSADTNXT.Foundation.NxtDeploymentSession] -or -not $adtConfig.ContainsKey('NXT')) { return }
			Write-ADTLogEntry -Message "Running [Neo42.Extensions] close actions for deployment status [$($adtSession.GetDeploymentStatus())]."

			# Restart apps that were closed during the deployment
			if (-not $adtSession.NXT.DeploymentType.IsUninstall -and
				$adtSession.GetDeploymentStatus() -eq [PSADT.Module.DeploymentStatus]::Complete -and
				$adtSession.NXT.SetupCfg['AskKillProcesses']['OpenClosedApps'] -eq '1' -and
				$adtSession.NXT.ClosedProcesses
			) {
				Write-ADTLogEntry -Message 'Reopening previously closed processes as configured in the package.'
				Start-NXTClosedProcess -ADTSession $adtSession
			}

			# Make sure the package registry root never ends up without subkeys, as external tools might remove it otherwise
			if ($adtSession.NXT.DeploymentType.IsMachinePart) {
				try {
					[Microsoft.Win32.RegistryKey]$rootKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
					[Microsoft.Win32.RegistryKey]$subKey = $rootKey.CreateSubKey("$([System.IO.Path]::GetDirectoryName($adtSession.NXT.Package.RegistryKey))\neo42APD")
					if (-not $subKey.GetValue('CreationDate')) { $subKey.SetValue('CreationDate', (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), [Microsoft.Win32.RegistryValueKind]::String) }
				}
				catch {
					# Best effort only, a failure here must not prevent the remaining close actions.
					Write-ADTLogEntry -Message "Failed to ensure the package registry root marker key: $($_.Exception.Message)" -DebugMessage
				}
				finally {
					if ($subKey) { $subKey.Close() }
					if ($rootKey) { $rootKey.Close() }
				}
			}

			# Clear the temporary folders
			[System.IO.DirectoryInfo]$pathBase = [System.IO.Path]::Combine((Get-ADTEnvironmentTable).envTemp, 'n42Tmp')
			try {
				if ($pathBase.Exists) {
					Write-ADTLogEntry -Message "Deleting temporary files from [$($pathBase.FullName)]."
					$pathBase.Delete($true)
				}
			}
			catch {
				# Best effort only, a failure here must not prevent the remaining close actions.
				Write-ADTLogEntry -Severity Warning -Message "Could not delete temporary base [$($pathBase.FullName)]: $($_.Exception.Message)"
			}

			# Don't run any actions. FastRetry indicates that the deployment has been deferred or should continue at a later time.
			if ($adtSession.GetDeploymentStatus() -eq [PSADT.Module.DeploymentStatus]::FastRetry) {
				Write-ADTLogEntry -Message 'Deployment status is FastRetry. Skipping close actions.'
				return
			}

			# Apply reboot settings (for machine part deployments only, user part deployments should not trigger a reboot)
			if ($adtSession.NXT.DeploymentType.IsMachinePart -and $adtSession.GetDeploymentStatus() -ne [PSADT.Module.DeploymentStatus]::Error) {
				[PSADTNXT.Deployment.RebootAction]$rebootAction = if ($adtSession.NXT.DeploymentType.IsInstall) { $adtSession.NXT.Install.Reboot } else { $adtSession.NXT.Uninstall.Reboot }
				if ($rebootAction -eq [PSADTNXT.Deployment.RebootAction]::Always) {
					Write-ADTLogEntry -Message 'Forcing a reboot exit code as configured in the package.'
					$adtSession.SetExitCode(3010)
				}
				elseif ($rebootAction -eq [PSADTNXT.Deployment.RebootAction]::Never -and
					$adtSession.GetDeploymentStatus() -eq [PSADT.Module.DeploymentStatus]::RestartRequired
				) {
					Write-ADTLogEntry -Message "Ignoring the current reboot exit code [$($adtSession.GetExitCode())] as configured in the package."
					$adtSession.SetExitCode(0)
				}
			}

			# Apply ExitWithMsiCodes. TODO: Drop on 4.2.0
			if ($adtSession.NXT.ExitWithMsiCodes) {
				Write-ADTLogEntry -Message 'Updating session exit codes in order to match MSI codes.'
				switch ($adtSession.GetDeploymentStatus()) {
					([PSADT.Module.DeploymentStatus]::RestartRequired) { $adtSession.SetExitCode(3010) }
					([PSADT.Module.DeploymentStatus]::Complete) { $adtSession.SetExitCode(0) }
				}
			}

			# Register the package state here in order to cache normal exits
			if ($adtSession.NXT.DeploymentType.IsMachinePart) { Register-NXTPackage -ADTSession $adtSession }

			# Deployment UIs are only shown by the machine part, as user parts would otherwise duplicate them
			if ($adtSession.NXT.DeploymentType.IsUserPart) {
				Write-ADTLogEntry -Message 'Skipping deployment UIs for the user part, as they are handled by the machine part.' -DebugMessage
				return
			}

			# Only explicitly show the progress balloon it will not be shown by Close-ADTInstallationProgress anyway
			if (-not $adtSession.NXT.SoftMigration.Result -and
				$adtSession.NXT.SetupCfg['Options']['ShowProgress'] -ne '1' -and
				$adtSession.NXT.SetupCfg['Options']['ShowBalloonNotifications'] -in @('1', '2')
			) {
				[System.Windows.Forms.ToolTipIcon]$icon = switch ($adtSession.GetDeploymentStatus()) {
					([PSADT.Module.DeploymentStatus]::FastRetry) { [System.Windows.Forms.ToolTipIcon]::Warning }
					([PSADT.Module.DeploymentStatus]::Error) { [System.Windows.Forms.ToolTipIcon]::Error }
					default { [System.Windows.Forms.ToolTipIcon]::Info }
				}
				Show-ADTBalloonTip -BalloonTipIcon $icon -BalloonTipText $adtStrings['BalloonTip'][$adtSession.GetDeploymentStatus().ToString()][$adtSession.DeploymentType.ToString()]
			}

			# Show the restart prompt if configured
			if ($adtSession.NXT.SetupCfg['Options']['ShowRestartPrompt'] -eq '1' -and
				$adtSession.GetDeploymentStatus() -eq [PSADT.Module.DeploymentStatus]::RestartRequired
			) {
				Show-ADTInstallationRestartPrompt -NoCountdown -AllowMove -NotTopMost:($adtSession.NXT.SetupCfg['AskKillProcesses']['TopMostWindow'] -ne '2')
			}

			# Show the error message to the user if activated
			if ($adtSession.GetDeploymentStatus() -eq [PSADT.Module.DeploymentStatus]::Error -and
				$adtSession.NXT.SetupCfg['Options']['ShowProgress'] -eq '1'
			) {
				$null = Show-ADTInstallationPrompt -ButtonRightText OK -NoWait `
					-NotTopMost:($adtSession.NXT.SetupCfg['AskKillProcesses']['TopMostWindow'] -ne '2') `
					-Title $adtStrings['BalloonTip']['Error'][$adtSession.DeploymentType.ToString()] `
					-Message ([System.String]::Format(
						$adtStrings['NXT']['ErrorMessage'],
						$adtSession.InstallTitle,
						$adtSession.NXT.ErrorPhase,
						$adtSession.GetExitCode(),
						$(if ($adtSession.NXT.ErrorMessage) { $adtSession.NXT.ErrorMessage } else { 'No error message provided.' })
					)
				)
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
