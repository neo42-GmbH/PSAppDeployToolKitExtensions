function Get-NXTPropertyFilter {
	<#
	.SYNOPSIS
	Gets a filter expression that compares a property of the pipeline object with a value.
	.DESCRIPTION
	The comparison operator is selected with a switch, like in Where-Object.
	.PARAMETER Property
	The name of the property to compare.
	.PARAMETER Value
	The value to compare with. It is escaped for use in a single quoted string.
	.PARAMETER EQ
	Compares with the -eq operator.
	.PARAMETER Like
	Compares with the -like operator.
	.PARAMETER Match
	Compares with the -match operator.
	.EXAMPLE
	Get-NXTPropertyFilter PSChildName -EQ '{GUID}'
	Returns: $_.PSChildName -eq '{GUID}'
	#>
	[OutputType([System.String])]
	[CmdletBinding(DefaultParameterSetName = 'EQ')]
	param (
		[Parameter(Mandatory, Position = 0)]
		[ValidatePattern('^\w+$')]
		[System.String]
		$Property,
		[Parameter(Mandatory, Position = 1)]
		[AllowEmptyString()]
		[System.String]
		$Value,
		[Parameter(Mandatory, ParameterSetName = 'EQ')]
		[System.Management.Automation.SwitchParameter]
		$EQ,
		[Parameter(Mandatory, ParameterSetName = 'Like')]
		[System.Management.Automation.SwitchParameter]
		$Like,
		[Parameter(Mandatory, ParameterSetName = 'Match')]
		[System.Management.Automation.SwitchParameter]
		$Match
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[System.String]$operator = if ($EQ) { 'eq' } elseif ($Like) { 'like' } elseif ($Match) { 'match' }
			return "`$_.$Property -$operator '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Value))'"
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
