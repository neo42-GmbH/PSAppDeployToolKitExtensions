using System;
using PSADTNXT.Application;

namespace PSADTNXT.WinGet.Correlation
{
	/// <summary>
	/// The state of the custom detection of a WinGet package. It is kept in the variables of the session.
	/// </summary>
	public sealed class NxtDetectionState
	{
		/// <summary>Identifies the application after the installation.</summary>
		public NxtApplicationCorrelator Correlator { get; }

		/// <summary>The criteria of the known application, or <see langword="null"/> as long as it has not been identified.</summary>
		public NxtApplicationCriteria? ApplicationCriteria { get; set; }

		/// <summary>The criteria this module added to the managed applications of the session, so the toolkit (un)hides the application.</summary>
		public NxtApplicationCriteria? ManagedCriteria { get; set; }

		/// <summary>The criteria to detect the application with: the known application or otherwise the WinGet manifest.</summary>
		public NxtApplicationCriteria CurrentCriteria => ApplicationCriteria ?? Correlator.Criteria;

		public NxtDetectionState(NxtApplicationCorrelator correlator)
		{
			Correlator = correlator ?? throw new ArgumentNullException(nameof(correlator));
		}
	}
}
