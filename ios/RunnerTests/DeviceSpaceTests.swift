#if DEBUG
import XCTest
@testable import Runner

final class DeviceSpaceTests: XCTestCase {
  func testUnknownAndContradictoryValuesAreNotAFullDisk() {
    let total = 512 * 1024 * 1024 * 1024
    XCTAssertNil(DeviceSpace.capacity(total: nil, free: 0))
    XCTAssertNil(DeviceSpace.capacity(total: 0, free: 0))
    XCTAssertNil(DeviceSpace.capacity(total: total, free: nil))
    XCTAssertNil(DeviceSpace.capacity(total: total, free: -1))
    XCTAssertNil(DeviceSpace.capacity(total: total, free: Int64(total) + 1))
    XCTAssertEqual(DeviceSpace.capacity(total: total, free: 0), ["total": Int64(total), "free": 0])
    XCTAssertEqual(DeviceSpace.capacity(total: total, free: Int64(total))?["free"], Int64(total))
  }

  func testCapacityIsForTheAppVolumeWithoutInventingAppUsage() throws {
    let values = try XCTUnwrap(DeviceSpace.read())
    let total = try XCTUnwrap(values["total"])
    let free = try XCTUnwrap(values["free"])
    XCTAssertGreaterThan(total, 0)
    XCTAssertTrue((0...total).contains(free))
    XCTAssertNil(values["appBytes"])
    XCTAssertNil(values["dataBytes"])
  }
}
#endif
