function Get-NXTPublisherFilter {
	<#
	.SYNOPSIS
	Gets a filter expression that matches the publisher of the pipeline object like WinGet.
	.DESCRIPTION
	Both publishers are normalized like WinGet (e.g. 'Microsoft Corporation' => 'microsoft') and must be equal.
	Like WinGet, an application without a publisher does not match an expected publisher.
	.PARAMETER Publisher
	The expected publisher of the application.
	.EXAMPLE
	Get-NXTPublisherFilter -Publisher 'Microsoft Corporation'
	Returns: [PSADTNXT.WinGet.Text.NxtNameNormalizer]::NormalizePublisher($_.Publisher) -eq 'microsoft'
	#>
	[OutputType([System.String])]
	[CmdletBinding()]
	param (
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
			[System.String]$normalizedPublisher = [PSADTNXT.WinGet.Text.NxtNameNormalizer]::NormalizePublisher($Publisher)
			return "[PSADTNXT.WinGet.Text.NxtNameNormalizer]::NormalizePublisher(`$_.Publisher) -eq '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($normalizedPublisher))'"
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
