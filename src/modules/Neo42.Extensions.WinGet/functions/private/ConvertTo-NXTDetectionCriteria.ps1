function ConvertTo-NXTDetectionCriteria {
	<#
	.SYNOPSIS
	Converts the detection criteria information from the WinGet manifest into a PSADTNXT.Application.NxtApplicationCriteria object.
	.DESCRIPTION
	Follows the WinGet logic to correlate installed applications with a package:
	- An application matches if ANY strong identifier (ProductCode, UpgradeCode, PackageFamilyName) matches.
	- Name and publisher are a weak match. They are only used if no visible application matches a strong identifier.
	- Like WinGet, system components are ignored entirely, except the ones hidden by a package (HiddenByPackage).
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
			# Strong identifiers (ProductCode, UpgradeCode, PackageFamilyName) and weak identifiers (name and publisher) are collected separately
			[System.Collections.Generic.List[System.String]]$strongFilters = [System.Collections.Generic.List[System.String]]::new()
			[System.Collections.Generic.List[System.String]]$weakFilters = [System.Collections.Generic.List[System.String]]::new()
			# Like WinGet, ignore system components, except the ones hidden by a package. Checked first, because SystemComponent is cheap
			# and HiddenByPackage is only read from the registry for hidden entries.
			[System.String]$visibleFilter = '(-not $_.SystemComponent -or $_.HiddenByPackage)'

			foreach ($entry in $Model.AppsAndFeaturesEntries) {
				# Test the ProductCode first, the UpgradeCode lookup is expensive
				if (-not [System.String]::IsNullOrWhiteSpace($entry.ProductCode)) {
					$strongFilters.Add((Get-NXTPropertyFilter PSChildName -EQ $entry.ProductCode))
				}
				if (-not [System.String]::IsNullOrWhiteSpace($entry.UpgradeCode)) {
					$strongFilters.Add((Get-NXTPropertyFilter UpgradeCode -EQ $entry.UpgradeCode))
				}
				if (-not [System.String]::IsNullOrWhiteSpace($entry.DisplayName)) {
					[System.String]$publisher = if ([System.String]::IsNullOrWhiteSpace($entry.Publisher)) { $Vendor } else { $entry.Publisher }
					if (($nameFilters = @(Get-NXTNameFilter -DisplayName $entry.DisplayName -Publisher $publisher)).Count -gt 0) {
						$weakFilters.Add("($([System.String]::Join(' -and ', $nameFilters)))")
					}
				}
			}

			# The PackageFamilyName identifies AppX packages. The package full name is <name>_<version>_<architecture>_<resourceId>_<publisherId>.
			if ($DeploymentMethod -eq [PSADTNXT.Deployment.DeploymentMethod]::AppX -and -not [System.String]::IsNullOrWhiteSpace($Model.PackageFamilyName)) {
				if ($Model.PackageFamilyName -notmatch '^(?<name>[\w.-]{3,50})_(?<publisherId>[a-hj-km-np-tv-z0-9]{13})$') {
					throw "The PackageFamilyName [$($Model.PackageFamilyName)] is not valid."
				}
				$strongFilters.Add((Get-NXTPropertyFilter PSChildName -Like "$($Matches['name'])_*_$($Matches['publisherId'])"))
			}

			# The installer ProductCode is a strong identifier as well
			if (-not [System.String]::IsNullOrWhiteSpace($Model.ProductCode)) {
				$strongFilters.Add((Get-NXTPropertyFilter PSChildName -EQ $Model.ProductCode))
			}

			# Like WinGet, the package name and publisher are always a weak identifier. Here the application name and vendor of the session.
			if (($nameFilters = @(Get-NXTNameFilter -DisplayName $Name -Publisher $Vendor)).Count -gt 0) {
				$weakFilters.Add("($([System.String]::Join(' -and ', $nameFilters)))")
			}

			# Use the strong identifiers if any visible application matches them. Only otherwise use name and publisher.
			# A weak match is only evaluated for applications that match by name, so the second lookup of the strong identifiers runs rarely.
			[System.String]$weakFilter = "($([System.String]::Join(' -or ', $weakFilters)))"
			[System.String]$strongFilter = "($([System.String]::Join(' -or ', $strongFilters)))"
			[System.String]$filter = if ($strongFilters.Count -gt 0 -and $weakFilters.Count -gt 0) {
				"$visibleFilter -and ($strongFilter -or ($weakFilter -and -not (Get-NXTApplication -Store '$($criteria['Store'])' -Filter { $visibleFilter -and $strongFilter } | Select-Object -First 1)))"
			}
			elseif ($strongFilters.Count -gt 0) {
				"$visibleFilter -and $strongFilter"
			}
			elseif ($weakFilters.Count -gt 0) {
				"$visibleFilter -and $weakFilter"
			}
			else {
				throw "The WinGet manifest and the application name [$Name] do not provide any information to detect the application."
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
