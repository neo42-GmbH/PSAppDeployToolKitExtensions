function ConvertTo-NXTPsArgumentString {
	<#
	.SYNOPSIS
	Converts a dictionary object to an argument list.
	.DESCRIPTION
	Converts a dictionary object to an argument list. The dictionary keys are used as the parameter names and the values are used as the parameter values.
	Be aware that only types that can be converted from and to a string are supported.
	Additionally, switch and boolean values are supported.
	.INPUTS
	System.Collections.Hashtable - The dictionary object to convert.

	System.Management.Automation.InvocationInfo - The bound parameters of the current command.
	.OUTPUTS
	System.String - The argument list.
	.PARAMETER InputObject
	The dictionary object to convert. If the keys are integers, they will be treated as positional parameters, otherwise they will be treated as named parameters.
	.PARAMETER StringDelimiter
	The string delimiter to use if the string value contains tokens that need to be escaped.
	.PARAMETER StringDelimiterReplacement
	The replacement string for string delimiters within the string value.
	.PARAMETER UseEnumValue
	Use the enum value instead of the enum name.
	.EXAMPLE
	@{ 'Key1' = 'Value1'; 'Key2' = 'Value2' } | ConvertTo-NXTPsArgumentString

	Will return a argument string with named parameters: `-Key1 "Value1" -Key2 "Value2"`.
	.EXAMPLE
	@{ 1 = 'Value1'; 2 = 'Value2' } | ConvertTo-NXTPsArgumentString

	Will return a argument string with positional parameters: `"Value1" "Value2"`.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseLiteralInitializerForHashtable', '', Justification = 'We need a copy here.')]
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Is used in scriptblock.')]
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSNxtAvoidBaseTypes', '', Justification = 'We do not know the sub type in advance.')]
	[OutputType([System.String])]
	[CmdletBinding()]
	param (
		[Parameter(Position = 0, Mandatory, ValueFromPipeline)]
		[Alias('BoundParameters', 'PSBoundParameters', 'ArgumentList')]
		[ValidateNotNull()]
		[System.Collections.Hashtable]
		$InputObject,
		[ValidateSet('"', '''')]
		[System.String]
		$StringDelimiter = '"',
		[PSDefaultValue(Value = 'StringDelimiter''s default escape replacement.')]
		[System.String]
		$StringDelimiterReplacement = $(if ($StringDelimiter -eq '"') { '`"' } else { "''" }),
		[System.Management.Automation.SwitchParameter]
		$UseEnumValue
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
		# PowerShell treats typographic quotes like an apostrophe, so its own escaping is used unless a replacement was specified
		[System.Boolean]$useNativeEscaping = $StringDelimiter -eq '''' -and -not $PSBoundParameters.ContainsKey('StringDelimiterReplacement')
		[System.Management.Automation.ScriptBlock]$quoteString = {
			param (
				[Parameter(Position = 0, Mandatory)]
				[AllowEmptyString()]
				[System.String]
				$Text
			)
			[System.String]$escapedText = if ($useNativeEscaping) {
				[System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Text)
			}
			else {
				$Text.Replace($StringDelimiter, $StringDelimiterReplacement)
			}
			return "${StringDelimiter}${escapedText}${StringDelimiter}"
		}
		[System.Management.Automation.ScriptBlock]$formatValue = {
			param (
				[Parameter(Mandatory)]
				[AllowNull()]
				[System.Object]
				$Value,
				[System.Management.Automation.SwitchParameter]
				$ForceEscapeString
			)
			if ($null -eq $Value) {
				return '$null'
			}
			if ($Value -is [System.Boolean] -or $Value -is [System.Management.Automation.SwitchParameter]) {
				return "`$$Value".ToLower()
			}
			if ($Value -is [System.DateTime]) {
				return "${StringDelimiter}$($Value.ToUniversalTime().ToString([System.Globalization.DateTimeFormatInfo]::InvariantInfo.UniversalSortableDateTimePattern))${StringDelimiter}"
			}
			if ($Value -is [System.Enum] -and $UseEnumValue) {
				return $Value.value__.ToString()
			}
			if ($Value -is [System.Management.Automation.ScriptBlock]) {
				return $Value.Ast.Extent.Text
			}
			if ($Value.GetType() -in @([System.Int16], [System.Int32], [System.Int64], [System.UInt16], [System.UInt32], [System.UInt64], [System.Byte], [System.SByte], [System.Decimal], [System.Single], [System.Double])) {
				return $Value.ToString()
			}
			if ($Value -is [System.IO.FileSystemInfo]) {
				return (& $quoteString $Value.FullName)
			}
			if ($Value -is [System.Collections.IDictionary]) {
				return '@{' + [System.String]::Join(
					';',
					(
						$Value.GetEnumerator() | & {
							process {
								if ($_.Key.ToString().Contains($StringDelimiter) -or [PSADTNXT.Shell.NxtPowerShell]::ContainsEscapableCharacters($_.Key.ToString())) {
									"$(& $quoteString $_.Key)=$(& $formatValue -Value $_.Value -ForceEscapeString)"
								}
								else {
									"$($_.Key)=$(& $formatValue -Value $_.Value -ForceEscapeString)"
								}
							}
						}
					)
				) + '}'
			}
			if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [System.String]) {
				return '@(' + [System.String]::Join(
					',',
					@($Value | & { process { & $formatValue -Value $_ -ForceEscapeString } })
				) + ')'
			}

			# Default behaviour is to output string representation
			[System.String]$stringValue = $Value.ToString()
			if ($ForceEscapeString -or [PSADTNXT.Shell.NxtPowerShell]::ContainsEscapableCharacters($stringValue)) {
				return (& $quoteString $stringValue)
			}
			else {
				return $stringValue
			}
		}
	}
	process {
		try {
			[System.Collections.Hashtable]$workingTable = [System.Collections.Hashtable]::new($InputObject)
			[System.Text.StringBuilder]$arguments = [System.Text.StringBuilder]::new()
			[System.Object[]]$positionalParameters = @($workingTable.Keys | Where-Object { $_ -is [System.Int32] } | Sort-Object)

			# Validate that positional parameters are sequential starting from 0
			for ($i = 0; $i -lt $positionalParameters.Length; $i++) {
				if (-not $positionalParameters.Contains($i)) {
					throw "Invalid positional parameter index [$i]. Positional parameters must be sequential starting from 0."
				}
			}


			# Append positional parameters
			foreach ($index in $positionalParameters) {
				$null = $arguments.Append(' ')
				$null = $arguments.Append((& $formatValue -Value $workingTable[$index]))
				$null = $workingTable.Remove($index)
			}

			# Append named parameters
			foreach ($kvp in $workingTable.GetEnumerator()) {
				if ($kvp.Key.ToString().Contains(' ')) {
					throw "Invalid parameter name '$($kvp.Key)'. Parameter names cannot contain spaces."
				}
				$null = $arguments.Append(" -$($kvp.Key):")
				$null = $arguments.Append((& $formatValue $kvp.Value))
			}

			# Remove the leading space and return the argument string
			if ($arguments.Length -gt 0) {
				$null = $arguments.Remove(0, 1)
			}
			return $arguments.ToString()
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
