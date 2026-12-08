function ConvertTo-NXTDetectionCriteria {
	<#
	.SYNOPSIS
	Converts the detection criteria information from the WinGet manifest into a PSADTNXT.Application.NxtApplicationCriteria object.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'It does not use plural nouns')]
	[OutputType([PSADTNXT.Application.NxtApplicationCriteria])]
	[CmdletBinding()]
	param (
		[PSADTNXT.WinGet.Configuration.WinGetConfigModel]
		[Parameter(Mandatory)]
		$Model,
		[Parameter(Mandatory)]
		[PSADTNXT.Deployment.DeploymentMethod]
		$DeploymentMethod,
		[Parameter(Mandatory)]
		[System.String]
		$Name,
		[Parameter(Mandatory)]
		[System.String]
		$Vendor,
		[Parameter(Mandatory)]
		[System.IO.FileInfo]
		$Installer
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[System.Collections.Hashtable]$criteria = @{}

			$criteria['Store'] = switch ($adtSession.NXT.Install.Method) {
				([PSADTNXT.Deployment.DeploymentMethod]::AppX) { [PSADTNXT.Application.ApplicationStore]::AppX }
				default { [PSADTNXT.Application.ApplicationStore]::ARP }
			}

			[System.Collections.Generic.List[System.String]]$filters = [System.Collections.Generic.List[System.String]]::new()
			if ($Model.AppsAndFeaturesEntries) {
				foreach ($entry in $Model.AppsAndFeaturesEntries) {
					[System.Collections.Generic.List[System.String]]$entryFilters = [System.Collections.Generic.List[System.String]]::new()
					if (-not [System.String]::IsNullOrWhiteSpace($entry.UpgradeCode) -and -not [System.String]::IsNullOrWhiteSpace($entry.ProductCode)) {
						$entryFilters.Add(
							'(' +
							"`$_.UpgradeCode -eq '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($entry.UpgradeCode))'" +
							' -or ' +
							"`$_.PSChildName -eq '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($entry.ProductCode))'" +
							')'
						)
					}
					elseif (-not [System.String]::IsNullOrWhiteSpace($entry.UpgradeCode)) {
						$entryFilters.Add("`$_.UpgradeCode -eq '$($entry.UpgradeCode)'")
					}
					elseif (-not [System.String]::IsNullOrWhiteSpace($entry.ProductCode)) {
						$entryFilters.Add("`$_.PSChildName -eq '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($entry.ProductCode))'")
					}

					if (-not [System.String]::IsNullOrWhiteSpace($entry.DisplayName)) {
						$entryFilters.Add("`$_.DisplayName -eq '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($entry.DisplayName))'")
					}
					if (-not [System.String]::IsNullOrWhiteSpace($entry.DisplayVersion)) {
						$entryFilters.Add("[PSADTNXT.Application.NxtVersion]::FromString('$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($entry.DisplayVersion))').Equals(`$_.DisplayVersion)")
					}
					if (-not [System.String]::IsNullOrWhiteSpace($entry.Publisher)) {
						$entryFilters.Add("`$_.Publisher -eq '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($entry.Publisher))'")
					}
					if ($null -ne $entry.InstallerType -and
						([System.Management.Automation.ScriptBlock]$methodFilter = Get-NXTMethodFilter -DeploymentMethod ([PSADTNXT.WinGet.Configuration.InstallerTypeExtensions]::ToDeploymentMethod($entry.InstallerType)) -PackageFamilyName $Model.PackageFamilyName)
					) {
						$entryFilters.Add($methodFilter.ToString().Trim())
					}

					if ($entryFilters) {
						$filters.Add("($([System.String]::Join(' -and ', $entryFilters)))")
					}
				}
			}
			elseif ($DeploymentMethod -eq [PSADTNXT.Deployment.DeploymentMethod]::AppX) {
				$filters.Add((Get-NXTMethodFilter -DeploymentMethod $DeploymentMethod -PackageFamilyName $Model.PackageFamilyName))
			}
			elseif (-not [System.String]::IsNullOrWhiteSpace($Model.ProductCode)) {
				$criteria['Identifier'] = $Model.ProductCode
			}
			elseif ($DeploymentMethod -eq [PSADTNXT.Deployment.DeploymentMethod]::MSI -and
				$Installer.Exists -and
				([System.Collections.ObjectModel.ReadOnlyDictionary[System.String, System.Object]]$msiProperties = Get-ADTMsiTableProperty -LiteralPath $Installer.FullName -Table 'Property' -InformationAction SilentlyContinue) -and
				-not [System.String]::IsNullOrWhiteSpace($msiProperties['UpgradeCode'])
			) {
				$filters.Add(
					"`$_.UpgradeCode -eq '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($msiProperties['UpgradeCode']))'" +
					' -or ' +
					"`$_.ProductCode -eq '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($msiProperties['ProductCode']))'"
				)
			}
			else {
				[System.Collections.Generic.List[System.String]]$entryFilters = [System.Collections.Generic.List[System.String]]::new()

				$entryFilters.Add("`$_.DisplayName -match '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent((ConvertTo-NXTRegexQuery -Text $Name)))'")
				$entryFilters.Add("`$_.Publisher -match '^`$|$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent((ConvertTo-NXTRegexQuery -Text $Vendor)))'")

				if (([System.Management.Automation.ScriptBlock]$methodFilter = Get-NXTMethodFilter -DeploymentMethod $DeploymentMethod)) {
					$entryFilters.Add($methodFilter.ToString().Trim())
				}

				$filters.Add([System.String]::Join(' -and ', $entryFilters))
			}

			if ($filters) {
				$criteria['Filter'] = [System.Management.Automation.ScriptBlock]::Create([System.String]::Join(' -or ', $filters))
			}

			return [PSADTNXT.Application.NxtApplicationCriteria]::FromHashtable($criteria)
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
