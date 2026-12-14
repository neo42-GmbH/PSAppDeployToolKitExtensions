function Invoke-NXTIntunePostAction {
	<#
	.SYNOPSIS
	Invokes Intune specific post session tasks.
	.DESCRIPTION
	If the deployment failed, the log files written during the session are archived to the log directory of the Intune Management Extension.
	Intune includes this directory when diagnostics are collected from the device.
Per package and deployment type, the current archive and as many previous ones as configured in Toolkit.LogMaxHistory are kept.
	#>
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
			[System.Collections.Generic.IReadOnlyDictionary[System.String, System.Object]]$adtEnvironment = Get-ADTEnvironmentTable
			[System.Collections.Hashtable]$adtConfig = Get-ADTConfig
			if ($adtSession.GetDeploymentStatus() -ne [PSADT.Module.DeploymentStatus]::Error) { return }

			[System.IO.DirectoryInfo]$imeLogDirectory = [System.IO.Path]::Combine($adtEnvironment.envProgramData, 'Microsoft', 'IntuneManagementExtension', 'Logs')
			if (-not $imeLogDirectory.Exists) {
				Write-ADTLogEntry -Severity Warning -Message "Cannot archive the logs, because the Intune Management Extension log directory [$($imeLogDirectory.FullName)] does not exist."
				return
			}

			if ([System.String]::IsNullOrWhiteSpace($adtSession.LogPath) -or -not [System.IO.Directory]::Exists($adtSession.LogPath)) {
				Write-ADTLogEntry -Severity Warning -Message 'Cannot archive the logs, because the session has no log directory.'
				return
			}

			# Only archive the logs written during this session, e.g. the toolkit log and the logs of the installers it started
			[System.DateTime]$sessionStart = $adtSession.CurrentDateTime
			[System.String[]]$logFiles = [System.IO.DirectoryInfo]::new($adtSession.LogPath).GetFiles() | & {
				process { if ($_.LastWriteTime -ge $sessionStart) { $_.FullName } }
			}
			if (-not $logFiles) {
				Write-ADTLogEntry -Severity Warning -Message "Cannot archive the logs, because no log files of this session were found in [$($adtSession.LogPath)]."
				return
			}

			[System.String]$archiveBaseName = "$($adtSession.InstallName)_$($adtSession.NXT.DeploymentType)_"
			[System.String]$archivePath = [System.IO.Path]::Combine($imeLogDirectory.FullName, "$archiveBaseName$($adtSession.CurrentDateTime.ToString('yyyyMMddHHmmss')).zip")
			Write-ADTLogEntry -Message "Archiving [$($logFiles.Count)] log files of the failed deployment to [$archivePath]."
			New-ADTZipFile -LiteralPath $logFiles -DestinationPath $archivePath -Force

			# Like the toolkit logs, keep the current archive of this package and deployment type plus the configured number of previous ones
			[System.Int32]$maxHistory = $adtConfig.Toolkit.LogMaxHistory
			$imeLogDirectory.GetFiles("$archiveBaseName*.zip") |
				Sort-Object -Property 'LastWriteTimeUtc' -Descending |
				Select-Object -Skip ($maxHistory + 1) |
				& {
					process {
						Write-ADTLogEntry -Message "Removing the old log archive [$($_.FullName)]."
						$_.Delete()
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
