function Get-NXTPropertyFilter {
	<#
	.SYNOPSIS
	Gets a filter expression that compares a property of the pipeline object with a value.
	.PARAMETER Property
	The name of the property to compare.
	.PARAMETER Value
	The value to compare with. It is escaped for use in a single quoted string.
	.PARAMETER Operator
	The comparison operator. Defaults to 'eq'.
	.EXAMPLE
	Get-NXTPropertyFilter -Property 'PSChildName' -Value '{GUID}'
	Returns: $_.PSChildName -eq '{GUID}'
	#>
	[OutputType([System.String])]
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[ValidatePattern('^\w+$')]
		[System.String]
		$Property,
		[Parameter(Mandatory)]
		[AllowEmptyString()]
		[System.String]
		$Value,
		[ValidateSet('eq', 'match')]
		[System.String]
		$Operator = 'eq'
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			return "`$_.$Property -$Operator '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Value))'"
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
