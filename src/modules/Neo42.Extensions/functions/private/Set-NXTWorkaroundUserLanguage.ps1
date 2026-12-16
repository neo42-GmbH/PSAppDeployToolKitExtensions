function Set-NXTWorkaroundUserLanguage {
	<#
	.SYNOPSIS
	WORKAROUND for PSADT 4.1.8: Prevents the module initialization from failing in disconnected user sessions.
	.DESCRIPTION
	Reevaluate this workaround on every PSADT update.

	Problem:
	Get-ADTRunAsActiveUser returns the active user of the device, even if the process runs as a different user in a disconnected session.
	Get-ADTStringLanguage then queries the language of that other user, which requires privileges a standard user lacks.
	Initialize-ADTModule throws and the user part exits with 60008.

	Workaround:
	Processes without administrative rights provide the language of their own user through the environment variable
	NXT_WORKAROUND_UI_LANGUAGE, which is referenced by UI.LanguageOverride in the config.psd1. This skips the failing query.

	Obsolete when:
	Initialize-ADTModule succeeds for a standard user in a disconnected session, while another user is active and UI.LanguageOverride is $null.

	To remove:
	Delete this function and its OnInit callback in ModuleFooter.ps1, then reset UI.LanguageOverride in the config.psd1 to $null.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'This is a private function')]
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			# Administrative processes are able to query the language of the active user
			if (Test-ADTCallerIsAdmin) { return }

			[System.String]$language = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Control Panel\International\User Profile', 'Languages', $null) | Select-Object -First 1
			if ([System.String]::IsNullOrWhiteSpace($language)) { $language = $PSUICulture }
			[System.Environment]::SetEnvironmentVariable('NXT_WORKAROUND_UI_LANGUAGE', $language, [System.EnvironmentVariableTarget]::Process)
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
