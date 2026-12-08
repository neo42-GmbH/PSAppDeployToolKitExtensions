function ConvertTo-NXTDetectionCriteria {
	<#
	.SYNOPSIS
	Converts the detection criteria information from the WinGet manifest into a PSADTNXT.Application.NxtApplicationCriteria object.
	.DESCRIPTION
	Follows the WinGet logic to correlate installed applications with a package:
	- An application matches if ANY strong identifier (ProductCode, UpgradeCode, PackageFamilyName) matches.
	- Name and publisher are only used as a weak match for entries without a strong identifier.
	- System components are ignored, except the ones hidden by a package.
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
		$Vendor
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[System.Collections.Hashtable]$criteria = @{
				Store = if ($DeploymentMethod -eq [PSADTNXT.Deployment.DeploymentMethod]::AppX) {
					[PSADTNXT.Application.ApplicationStore]::AppX
				}
				else {
					[PSADTNXT.Application.ApplicationStore]::ARP
				}
			}
			[System.Collections.Generic.List[System.String]]$filters = [System.Collections.Generic.List[System.String]]::new()

			# One filter per AppsAndFeatures entry: strong identifiers if available, otherwise name and publisher
			foreach ($entry in $Model.AppsAndFeaturesEntries) {
				[System.Collections.Generic.List[System.String]]$entryFilters = [System.Collections.Generic.List[System.String]]::new()
				[System.Collections.Generic.List[System.String]]$codeFilters = [System.Collections.Generic.List[System.String]]::new()

				# Test the ProductCode first, the UpgradeCode lookup is expensive
				if (-not [System.String]::IsNullOrWhiteSpace($entry.ProductCode)) {
					$codeFilters.Add((Get-NXTPropertyFilter -Property 'PSChildName' -Value $entry.ProductCode))
				}
				if (-not [System.String]::IsNullOrWhiteSpace($entry.UpgradeCode)) {
					$codeFilters.Add((Get-NXTPropertyFilter -Property 'UpgradeCode' -Value $entry.UpgradeCode))
				}

				if ($codeFilters.Count -gt 0) {
					$entryFilters.Add("($([System.String]::Join(' -or ', $codeFilters)))")
				}
				elseif (-not [System.String]::IsNullOrWhiteSpace($entry.DisplayName)) {
					[System.String]$publisher = if ([System.String]::IsNullOrWhiteSpace($entry.Publisher)) { $Vendor } else { $entry.Publisher }
					Get-NXTNameFilter -DisplayName $entry.DisplayName -Publisher $publisher | & { process { $entryFilters.Add($_) } }
				}
				else {
					# Entries without any identifying information would match every application
					continue
				}

				if ($null -ne $entry.InstallerType -and
					([System.String]$methodFilter = Get-NXTMethodFilter -DeploymentMethod ([PSADTNXT.WinGet.Configuration.InstallerTypeExtensions]::ToDeploymentMethod($entry.InstallerType)) -PackageFamilyName $Model.PackageFamilyName)
				) {
					$entryFilters.Add($methodFilter)
				}
				$filters.Add("($([System.String]::Join(' -and ', $entryFilters)))")
			}

			# The PackageFamilyName identifies AppX packages
			if ($filters.Count -eq 0 -and
				$DeploymentMethod -eq [PSADTNXT.Deployment.DeploymentMethod]::AppX -and
				([System.String]$appxFilter = Get-NXTMethodFilter -DeploymentMethod $DeploymentMethod -PackageFamilyName $Model.PackageFamilyName)
			) {
				$filters.Add($appxFilter)
			}

			# The installer ProductCode is a strong identifier as well. Use it as identifier if it is the only one, which allows a direct lookup.
			if (-not [System.String]::IsNullOrWhiteSpace($Model.ProductCode)) {
				if ($filters.Count -gt 0) {
					$filters.Add("($(Get-NXTPropertyFilter -Property 'PSChildName' -Value $Model.ProductCode))")
				}
				else {
					$criteria['Identifier'] = $Model.ProductCode
				}
			}

			# Without any information from the manifest, fall back to the application name and vendor of the session
			if ($filters.Count -eq 0 -and -not $criteria.ContainsKey('Identifier')) {
				[System.Collections.Generic.List[System.String]]$fallbackFilters = [System.Collections.Generic.List[System.String]]::new()
				$fallbackFilters.Add((Get-NXTPropertyFilter -Property 'DisplayName' -Operator 'match' -Value (ConvertTo-NXTRegexQuery -Text $Name)))
				$fallbackFilters.Add((Get-NXTPropertyFilter -Property 'Publisher' -Operator 'match' -Value "^`$|$(ConvertTo-NXTRegexQuery -Text $Vendor)"))
				if ($DeploymentMethod -ne [PSADTNXT.Deployment.DeploymentMethod]::AppX -and
					([System.String]$methodFilter = Get-NXTMethodFilter -DeploymentMethod $DeploymentMethod)
				) {
					$fallbackFilters.Add($methodFilter)
				}
				$filters.Add("($([System.String]::Join(' -and ', $fallbackFilters)))")
			}

			# Like WinGet, ignore system components, except the ones hidden by a package
			[System.String]$filter = '(-not $_.SystemComponent -or $_.HiddenByPackage)'
			if ($filters.Count -gt 0) {
				$filter += " -and ($([System.String]::Join(' -or ', $filters)))"
			}
			$criteria['Filter'] = [System.Management.Automation.ScriptBlock]::Create($filter)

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
