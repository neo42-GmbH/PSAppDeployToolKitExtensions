function Get-NXTRegisteredPackage {
	<#
	.SYNOPSIS
	Retrieves information about NXT registered packages on the current machine.
	.DESCRIPTION
	Gets details of the registered application packages installed on a local machine.
	The function fetches details such as PackageGUID and InstallState.
	.OUTPUTS
	PSADTNXT.Package.NxtRegisteredPackage[] - An array of NxtRegisteredPackage objects.
	.PARAMETER PackageId
	Filters the results based on the specified package ID.
	.PARAMETER Installed
	Filters the results based on the installation state of the package.
	.PARAMETER Exclude
	Excludes the specified package IDs from the results.
	.PARAMETER RegistryKeyName
	Filters the results based on the specified registry packages key.
	.PARAMETER Filter
	An optional script block used to filter the retrieved packages. The script block should return $true for the desired package(s).
	.PARAMETER Application
	Gets the package related to the specified InstalledApplication object.
	.PARAMETER ADTSession
	Gets the package related to the specified NxtDeploymentSession object.
	.EXAMPLE
	Get-NXTRegisteredPackage -PackageId "{12345678-1234-1234-1234-123456789012}" -Installed $false

	This example retrieves information about a specific package that is registered but not installed.
	.EXAMPLE
	Get-NXTRegisteredPackage -RegistryKeyName neoPackages -PackageId "{12345678-1234-1234-1234-123456789012}"

	This example retrieves information about a specific package that is registered under the "neoPackages" registry key.
	This does not rely on the uninstall key back reference being present, so it can be used to get information about packages that are registered but not installed.
	.EXAMPLE
	Get-NXTRegisteredPackage -Filter { $_.Developer -eq 'neo42' -and $_.Version -ge [System.Version]'2.0' }

	This example retrieves all installed packages of the developer "neo42" with a version of 2.0 or higher.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The parameter is used in the function body.')]
	[OutputType([PSADTNXT.Package.NxtRegisteredPackage[]])]
	[CmdletBinding(DefaultParameterSetName = 'Filter')]
	param (
		[Parameter(ParameterSetName = 'Filter')]
		[ValidateNotNull()]
		[Alias('PackageGUID')]
		[System.Guid]
		$PackageId,
		[Parameter(ParameterSetName = 'Filter')]
		[System.Boolean]
		$Installed,
		[Parameter(ParameterSetName = 'Filter')]
		[ValidateNotNull()]
		[System.Guid[]]
		$Exclude,
		[Parameter(ParameterSetName = 'Filter')]
		[Alias('RegPackagesKey', 'RegistryKey')]
		[ValidateNotNullOrEmpty()]
		[System.String]
		$RegistryKeyName,
		[Parameter(ParameterSetName = 'Filter')]
		[ValidateNotNull()]
		[System.Management.Automation.ScriptBlock]
		$Filter,

		[Parameter(ParameterSetName = 'Application', Mandatory, ValueFromPipeline)]
		[ValidateNotNull()]
		[PSADT.Types.InstalledApplication]
		$Application,

		[Parameter(ParameterSetName = 'Session')]
		[ValidateNotNull()]
		[PSADTNXT.Foundation.NxtDeploymentSession]
		$ADTSession
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			switch ($PSCmdlet.ParameterSetName) {
				'Filter' {
					[System.Collections.Generic.Dictionary[System.String, System.Object]]$params = $PSBoundParameters

					return $(
						[PSADTNXT.Package.NxtRegisteredPackage]$package = $null
						# If we know the registry key name and package ID, we can try to get the package directly. Otherwise, we get all packages and filter them (which requires uninstall key back reference to be present).
						if ($params.ContainsKey('RegistryKeyName') -and
							$params.ContainsKey('PackageId') -and
							[PSADTNXT.Package.NxtRegisteredPackage]::TryGetPackage("$RegistryKeyName\$($PackageId.ToString('B').ToUpper())", [ref]$package)
						) {
							$package
						}
						else {
							[PSADTNXT.Package.NxtRegisteredPackage]::GetPackages()
						}
					) | & {
						begin {
							[System.String[]]$excludes = if ($params.ContainsKey('Exclude')) { $Exclude | & { process { $_.ToString('B') } } } else { @() }
						}
						process {
							if ((-not $params.ContainsKey('RegistryKeyName') -or $_.RegistryName -eq $RegistryKeyName) -and
								(-not $params.ContainsKey('PackageId') -or $_.GUID -eq $PackageId.ToString('B')) -and
								(-not $params.ContainsKey('Installed') -or $_.IsInstalled -eq $Installed) -and
								(-not $params.ContainsKey('Exclude') -or $_.GUID -notin $excludes) -and
								(-not $params.ContainsKey('Filter') -or (Where-Object -InputObject $_ -FilterScript $Filter))
							) { return $_ }
						}
					}
				}
				'Application' {
					[PSADTNXT.Package.NxtRegisteredPackage]$package = $null
					if ([PSADTNXT.Package.NxtRegisteredPackage]::TryGetPackage($Application, [ref]$package)) {
						return $package
					}
					else {
						Write-ADTLogEntry -Severity Warning -Message 'The specified application cannot be resolved to a registered package. Either the reference is missing or the package is not registered.'
					}
				}
				'Session' {
					if ([PSADTNXT.Package.NxtRegisteredPackage]$sessionPackage = $ADTSession.NXT.Package.GetRegisteredPackage()) {
						return $sessionPackage
					}
					else {
						Write-ADTLogEntry -Severity Warning -Message 'The specified session has not been registered yet.'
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
