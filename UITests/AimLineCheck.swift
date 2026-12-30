import XCTest

final class AimLineCheck: XCTestCase {
    func testHold() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetSave"]
        app.launch()
        var scene = app.otherElements["gameScene"]
        if !scene.waitForExistence(timeout: 30) { scene = app.descendants(matching: .any)["gameScene"] }
        XCTAssertTrue(app.buttons["restartButton"].waitForExistence(timeout: 30))
        app.dismissIconChangeAlert()
        Thread.sleep(forTimeInterval: 1.5)
        func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { scene.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        print("AIM hold start \(Date())")
        at(0.92, 0.6).press(forDuration: 5, thenDragTo: at(0.95, 0.72), withVelocity: .slow, thenHoldForDuration: 5)
        print("AIM second \(Date())")
        Thread.sleep(forTimeInterval: 2)
        at(0.1, 0.62).press(forDuration: 5, thenDragTo: at(0.12, 0.55), withVelocity: .slow, thenHoldForDuration: 3)
        print("AIM end \(Date())")
    }
}
