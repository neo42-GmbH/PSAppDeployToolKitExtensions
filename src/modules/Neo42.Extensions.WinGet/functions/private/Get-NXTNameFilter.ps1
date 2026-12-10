function Get-NXTNameFilter {
	<#
	.SYNOPSIS
	Gets the filter expressions to match an application by display name and publisher. Outputs one expression for each.
	.DESCRIPTION
	Like WinGet, the expected and the installed display name are normalized (versions, architectures, locales, bracketed text and legal entity suffixes are removed) and must be equal.
	The expected name is normalized once, so only the installed name is normalized during detection.
	The publisher must match after the WinGet publisher normalization, see Get-NXTPublisherFilter.
	Outputs nothing if the display name is empty after the normalization.
	.PARAMETER DisplayName
	The expected display name of the application.
	.PARAMETER Publisher
	The expected publisher of the application.
	#>
	[OutputType([System.String])]
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[ValidateNotNullOrEmpty()]
		[System.String]
		$DisplayName,
		[Parameter(Mandatory)]
		[AllowEmptyString()]
		[System.String]
		$Publisher
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			# A name without any letter or digit after the normalization would match unrelated applications
			[System.String]$normalizedName = [PSADTNXT.WinGet.Text.NxtNameNormalizer]::NormalizeName($DisplayName)
			if ([System.String]::IsNullOrEmpty($normalizedName)) {
				Write-ADTLogEntry -Message "The display name [$DisplayName] is empty after the normalization and is not used for detection." -Severity 2
				return
			}

			"[PSADTNXT.WinGet.Text.NxtNameNormalizer]::NormalizeName(`$_.DisplayName) -eq '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($normalizedName))'"
			Get-NXTPublisherFilter -Publisher $Publisher
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
