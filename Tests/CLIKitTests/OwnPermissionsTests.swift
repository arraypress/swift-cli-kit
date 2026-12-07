import Foundation
import Testing

@testable import CLIKit

@Suite("OwnPermissions")
struct OwnPermissionsTests {

    // The test runner is ad-hoc or development signed with no team in CI, so
    // the guard that keeps development builds borrowing Terminal's grant holds.
    @Test func unsignedBuildsDoNotRelaunch() {
        if !OwnPermissions.isTeamSigned() {
            OwnPermissions.becomeResponsible()  // returns: nothing was spawned
        }
        #expect(getenv(OwnPermissions.environmentKey) == nil)
    }

    @Test func theMarkerKeyIsStable() {
        // Tools and docs name it; renaming it would re-launch in a loop
        // against an older copy.
        #expect(OwnPermissions.environmentKey == "ARRAYPRESS_OWN_PERMISSIONS")
    }
}
