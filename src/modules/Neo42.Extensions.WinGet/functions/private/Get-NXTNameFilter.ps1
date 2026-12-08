function Get-NXTNameFilter {
	<#
	.SYNOPSIS
	Gets the filter expressions to match an application by display name and publisher. Outputs one expression for each.
	.DESCRIPTION
	Similar to the WinGet name normalization, version tokens are removed from both the expected and the installed display name before comparing.
	The publisher matches loosely and may be empty.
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
			[System.String]$versionPattern = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($script:VersionTokenPattern)
			[System.String]$nameQuery = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent((ConvertTo-NXTRegexQuery -Text $DisplayName -RemoveVersion -Exact))

			"((`$_.DisplayName -replace '$versionPattern', ' ') -match '$nameQuery')"
			Get-NXTPropertyFilter -Property 'Publisher' -Operator 'match' -Value "^`$|$(ConvertTo-NXTRegexQuery -Text $Publisher)"
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
