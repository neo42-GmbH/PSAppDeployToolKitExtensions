namespace PSADTNXT.Application
{
	/// <summary>
	/// Defines which parts of a version are compared with a target version.
	/// </summary>
	public enum VersionMatchMode
	{
		/// <summary>
		/// All parts and labels are compared. Missing parts are treated as 0.
		/// </summary>
		Exact,

		/// <summary>
		/// Only the parts and labels that are specified by the target version are compared, e.g. '8.20.1.4711' and 'ad 8.20.1' are equal to the target '8.20.1'.
		/// </summary>
		TargetPrecision
	}
}