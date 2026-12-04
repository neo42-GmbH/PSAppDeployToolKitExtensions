using System;

namespace PSADTNXT.UI
{
	/// <summary>
	/// Display and behavior options of the legacy installation welcome dialog.
	/// The member names match the switch parameters of the legacy UI script.
	/// </summary>
	[Flags]
	public enum LegacyWelcomeOptions
	{
		/// <summary>
		/// No options are set.
		/// </summary>
		None = 0,

		/// <summary>
		/// Shows the custom text from the string table.
		/// </summary>
		CustomText = 1 << 0,

		/// <summary>
		/// Does not show the dialog as a top-most window.
		/// </summary>
		NotTopMost = 1 << 1,

		/// <summary>
		/// Periodically brings the dialog back to the top.
		/// </summary>
		PersistPrompt = 1 << 2,

		/// <summary>
		/// Hides the button to close the blocking applications.
		/// </summary>
		HideCloseButton = 1 << 3,

		/// <summary>
		/// Allows the user to move the dialog.
		/// </summary>
		AllowMove = 1 << 4,

		/// <summary>
		/// Minimizes all windows while the dialog is shown.
		/// </summary>
		MinimizeWindows = 1 << 5,

		/// <summary>
		/// Allows the user to defer the deployment.
		/// </summary>
		AllowDeferCloseProcesses = 1 << 6
	}
}
