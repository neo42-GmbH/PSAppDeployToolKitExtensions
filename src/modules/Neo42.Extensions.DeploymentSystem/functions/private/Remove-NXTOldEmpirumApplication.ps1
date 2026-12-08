function Remove-NXTOldEmpirumApplication {
	<#
	.SYNOPSIS
	Uninstalls old empirum application versions based on the specified parameters and PackageConfig object settings.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'This is an internal function.')]
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
		[System.Collections.Generic.IReadOnlyDictionary[System.String, System.Object]]$adtEnvironment = Get-ADTEnvironmentTable

		[System.Collections.Generic.List[Microsoft.Win32.RegistryKey]]$empirumMachineVersionKeys = [System.Collections.Generic.List[Microsoft.Win32.RegistryKey]]::new()
		[System.String]$regPackageKey = $adtSession.NXT.Package.RegistryKey.Split('\')[1]
		[System.String]$keyRef = "$($regPackageKey)\$($adtSession.AppVendor)\$($adtSession.AppName)\*"

		# These keys were previously used to register empirum packages. Unregister them and use them to lookup the backreference.
		[Microsoft.Win32.RegistryKey[]]$empirumMachineUninstallKeys = [PSADTNXT.Extensions.NxtRegistryExtensions]::GetAllViews() | & {
			process {
				[Microsoft.Win32.RegistryKey]$baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $_)
				[Microsoft.Win32.RegistryKey]$uninstallRoot = $baseKey.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')
				$uninstallRoot.GetSubKeyNames() | & {
					process {
						if (-not ([Microsoft.Win32.RegistryKey]$uninstallKey = $uninstallRoot.OpenSubKey($_))) { return }
						[System.String]$machineKeyName = $uninstallKey.GetValue('MachineKeyName')
						if ($machineKeyName -like $keyRef -and
							$machineKeyName -notlike "*\$($adtSession.AppVersion)" -and
							$uninstallKey.GetValue('UninstallString') -like '*\setup.exe*\setup.inf*'
						) {
							if (([Microsoft.Win32.RegistryKey]$machineKey = $baseKey.OpenSubKey('SOFTWARE\' + $machineKeyName))) {
								$empirumMachineVersionKeys.Add($machineKey)
							}
							return $uninstallKey
						}
						$uninstallKey.Close()
					}
				}
				$uninstallRoot.Close()
				$baseKey.Close()
			}
		}

		# Track all applications that are registered in the same subkey subkey as this package
		if (([Microsoft.Win32.RegistryKey]$staticEmpirumMachineAppKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey(
					[Microsoft.Win32.RegistryHive]::LocalMachine,
					[Microsoft.Win32.RegistryView]::Registry64 # Is always the highest registry available.
				).OpenSubKey("SOFTWARE\$regPackageKey\$($adtSession.AppVendor)\$($adtSession.AppName)"))
		) {
			# Compare by provider path, as the key name does not tell the 32-bit and 64-bit view apart.
			[System.String[]]$knownVersionKeyPaths = $empirumMachineVersionKeys | & { process { [PSADTNXT.Shell.NxtPowerShell]::ToPSProviderPath($_) } }
			$staticEmpirumMachineAppKey.GetSubKeyNames() | & {
				process {
					if ($_ -eq $adtSession.AppVersion) { return }
					[Microsoft.Win32.RegistryKey]$staticEmpirumMachineVersionKey = $staticEmpirumMachineAppKey.OpenSubKey($_)
					if ([PSADTNXT.Shell.NxtPowerShell]::ToPSProviderPath($staticEmpirumMachineVersionKey) -notin $knownVersionKeyPaths) {
						$empirumMachineVersionKeys.Add($staticEmpirumMachineVersionKey)
					}
					else {
						$staticEmpirumMachineVersionKey.Close()
					}
				}
			}
			$staticEmpirumMachineAppKey.Close()
		}

		if ($empirumMachineVersionKeys) {
			Show-NXTInstallationWelcome -ADTSession $adtSession -DeploymentDefaults -NoBalloonTip
		}

		foreach ($empirumMachineVersionKey in $empirumMachineVersionKeys) {
			if ([Microsoft.Win32.RegistryKey]$empirumMachineSetupKey = $empirumMachineVersionKey.OpenSubKey('Setup')) {
				if ($adtSession.NXT.Package.UninstallOld) {
					if (-not ([System.String]$uninstallString = $empirumMachineSetupKey.GetValue('UninstallString')) -or
						-not ([System.Collections.Generic.List[System.String]]$uninstallStringParts = try { ConvertFrom-NXTCommandLine -InputObject $uninstallString } catch { $null }) -or
						-not ([System.IO.FileInfo]$setupInf = $uninstallStringParts.Find({ $args[0] -like '*\Setup.inf' }))
					) {
						Write-ADTLogEntry -Severity Warning -Message "The Empirum uninstall string [$uninstallString] cannot be parsed. Skipping uninstallation."
					}
					elseif (-not ([System.IO.FileInfo]$setupExe = [PSADTNXT.Shell.NxtCommandLine]::SearchPath($uninstallStringParts[0], [System.EnvironmentVariableTarget]::Machine)) -or -not $setupExe.Exists) {
						Write-ADTLogEntry -Severity Warning -Message "The linked [$($setupExe.FullName)] was not found. Assuming the agent was removed. Skipping uninstallation."
					}
					elseif (-not $setupInf.Exists) {
						Write-ADTLogEntry -Severity Warning -Message "The linked [$($setupInf.FullName)] was not found. Maybe the package was reinstalled manually? Skipping uninstallation."
					}
					else {
						Write-ADTLogEntry -Message "Uninstalling old Empirum package [$($empirumMachineVersionKey.Name)]."
						[System.Boolean]$machineSetup = $empirumMachineSetupKey.GetValue('MachineSetup') -eq '1'
						[System.String]$logFilePath = [System.IO.Path]::Combine($adtSession.LogPath, "emp_old_uninstall_$($adtEnvironment.DeploymentTimestamp).log")

						[System.Collections.Generic.List[System.String]]$arguments = $uninstallStringParts.GetRange(1, $uninstallStringParts.Count - 1)
						$arguments.AddRange(([System.String[]]@('/X8', '/S0', '/F', "/E+$logFilePath")))
						if ($machineSetup) { $arguments.Add('/AW') }

						$adtSession.NXT.ProcessResults.Add((Start-ADTProcess -PassThru -FilePath $setupExe.FullName -ArgumentList $arguments -ExitOnProcessFailure))

						# Clear the old Empirum app path
						if (([System.String]$appPath = $empirumMachineSetupKey.GetValue('AppPath')) -and [System.IO.Directory]::Exists($appPath)) {
							Write-ADTLogEntry -Message "Clearing old Empirum directory [$appPath]."
							[System.IO.Directory]::Delete($appPath, $true)
							Remove-NXTEmptyFolder -Path "$appPath\.." -RootPath "$appPath\..\.."
						}
					}
				}
				$empirumMachineSetupKey.Close()
			}

			Write-ADTLogEntry -Message "Deleting old Empirum registration [$($empirumMachineVersionKey.Name)]."
			[System.String]$empirumMachineVersionKeyPath = [PSADTNXT.Shell.NxtPowerShell]::ToPSProviderPath($empirumMachineVersionKey)
			[System.String]$empirumMachineAppKeyPath = $empirumMachineVersionKeyPath.Substring(0, $empirumMachineVersionKeyPath.LastIndexOf('\'))
			[System.String]$empirumMachineVendorKeyPath = $empirumMachineAppKeyPath.Substring(0, $empirumMachineAppKeyPath.LastIndexOf('\'))
			[PSADTNXT.Extensions.NxtRegistryExtensions]::DeleteTree($empirumMachineVersionKey)
			$empirumMachineVersionKey.Close()
			Remove-NXTEmptyRegistryKey -Key $empirumMachineAppKeyPath
			Remove-NXTEmptyRegistryKey -Key $empirumMachineVendorKeyPath
		}

		$empirumMachineUninstallKeys | & {
			process {
				Write-ADTLogEntry -Message "Deleting old Empirum uninstall key [$($_.Name)]"
				[PSADTNXT.Extensions.NxtRegistryExtensions]::Delete($_)
				$_.Close()
			}
		}

		if ([PSADT.Types.UserProfile[]]$userProfiles = Get-ADTUserProfiles -ExcludeDefaultUser -InformationAction SilentlyContinue) {
			Invoke-ADTAllUsersRegistryAction -UserProfiles $userProfiles -InformationAction SilentlyContinue -ScriptBlock {
				[System.String]$sidValue = $_.SID.Value
				[PSADTNXT.Extensions.NxtRegistryExtensions]::GetAllViews() | & {
					process {
						[Microsoft.Win32.RegistryKey]$baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::Users, $_)
						if (-not ([Microsoft.Win32.RegistryKey]$uninstallRoot = $baseKey.OpenSubKey("$sidValue\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"))) {
							$baseKey.Close()
							return
						}

						$uninstallRoot.GetSubKeyNames() | & {
							process {
								if (-not ([Microsoft.Win32.RegistryKey]$uninstallKey = $uninstallRoot.OpenSubKey($_))) { return }
								[System.String]$machineKeyName = $uninstallKey.GetValue('MachineKeyName')
								if ($machineKeyName -like $keyRef -and
									$machineKeyName -notlike "*\$($adtSession.AppVersion)" -and
									$uninstallKey.GetValue('UninstallString') -like '*\setup.exe*\setup.inf*'
								) {
									if (([Microsoft.Win32.RegistryKey]$empirumUserVersionKey = $baseKey.OpenSubKey('SOFTWARE\' + $machineKeyName))) {
										[System.String]$empirumUserVersionKeyPath = [PSADTNXT.Shell.NxtPowerShell]::ToPSProviderPath($empirumUserVersionKey)
										[System.String]$empirumUserAppKeyPath = $empirumUserVersionKeyPath.Substring(0, $empirumUserVersionKeyPath.LastIndexOf('\'))
										[System.String]$empirumUserVendorKeyPath = $empirumUserAppKeyPath.Substring(0, $empirumUserAppKeyPath.LastIndexOf('\'))
										[PSADTNXT.Extensions.NxtRegistryExtensions]::DeleteTree($empirumUserVersionKey)
										$empirumUserVersionKey.Close()
										Remove-NXTEmptyRegistryKey -Key $empirumUserAppKeyPath
										Remove-NXTEmptyRegistryKey -Key $empirumUserVendorKeyPath
									}
									[PSADTNXT.Extensions.NxtRegistryExtensions]::Delete($uninstallKey)
								}
								$uninstallKey.Close()
							}
						}
						$uninstallRoot.Close()
						$baseKey.Close()
					}
				}
				if (([Microsoft.Win32.RegistryKey]$staticEmpirumUserAppKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey(
							[Microsoft.Win32.RegistryHive]::Users,
							[Microsoft.Win32.RegistryView]::Registry64 # Is always the highest registry available.
						).OpenSubKey("$sidValue\SOFTWARE\$regPackageKey\$($adtSession.AppVendor)\$($adtSession.AppName)"))
				) {
					$staticEmpirumUserAppKey.GetSubKeyNames() | & {
						process {
							if ($_ -eq $adtSession.AppVersion) { return }
							[Microsoft.Win32.RegistryKey]$staticEmpirumUserVersionKey = $staticEmpirumUserAppKey.OpenSubKey($_)
							[PSADTNXT.Extensions.NxtRegistryExtensions]::DeleteTree($staticEmpirumUserVersionKey)
							$staticEmpirumUserVersionKey.Close()
						}
					}
					$staticEmpirumUserAppKey.Close()
				}
			}
		}

		Update-NXTDetectionStatus -ADTSession $adtSession
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
