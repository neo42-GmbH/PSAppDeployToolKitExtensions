function ConvertTo-NXTRegexQuery {
	<#
	.SYNOPSIS
	Converts a text into a loose regular expression, where every sequence of non-alphanumeric characters is treated as a word boundary.
	.PARAMETER Text
	The text to convert.
	.PARAMETER RemoveVersion
	Removes version-like tokens (e.g. '24.08', 'v1.2.3', '2015-2022') before converting, similar to the WinGet name normalization.
	.PARAMETER Exact
	Creates an anchored expression, where word boundaries only match non-alphanumeric characters. Without this switch, word boundaries match anything.
	#>
	[OutputType([System.String])]
	[CmdletBinding()]
	param (
		[Parameter(Position = 0, Mandatory, ValueFromPipeline)]
		[System.String]
		$Text,
		[System.Management.Automation.SwitchParameter]
		$RemoveVersion,
		[System.Management.Automation.SwitchParameter]
		$Exact
	)

	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
		[System.Text.RegularExpressions.Regex]$wordBoundaryRegex = [System.Text.RegularExpressions.Regex]::new('[^A-Za-z0-9]+', [System.Text.RegularExpressions.RegexOptions]::Compiled)
		[System.String]$boundary = if ($Exact) { '[^A-Za-z0-9]+' } else { '.*' }
	}
	process {
		try {
			if ($RemoveVersion) {
				$Text = [System.Text.RegularExpressions.Regex]::Replace($Text, $script:VersionTokenPattern, ' ')
			}
			if ($Exact) {
				$Text = $wordBoundaryRegex.Replace($Text, '___BOUND___') -replace '^(___BOUND___)+|(___BOUND___)+$', ''
				$Text = [System.Text.RegularExpressions.Regex]::Escape($Text)
				$Text = [System.Text.RegularExpressions.Regex]::Replace($Text, '(___BOUND___)+', $boundary)
				return "^[^A-Za-z0-9]*$Text[^A-Za-z0-9]*`$"
			}
			$Text = $wordBoundaryRegex.Replace($Text, '___BOUND___')
			$Text = [System.Text.RegularExpressions.Regex]::Escape($Text)
			return [System.Text.RegularExpressions.Regex]::Replace($Text, '(___BOUND___)+', $boundary)
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
