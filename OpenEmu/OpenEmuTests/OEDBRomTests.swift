// Copyright (c) 2026, OpenEmu Team
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
//     * Redistributions of source code must retain the above copyright
//       notice, this list of conditions and the following disclaimer.
//     * Redistributions in binary form must reproduce the above copyright
//       notice, this list of conditions and the following disclaimer in the
//       documentation and/or other materials provided with the distribution.
//     * Neither the name of the OpenEmu Team nor the
//       names of its contributors may be used to endorse or promote products
//       derived from this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY OpenEmu Team ''AS IS'' AND ANY
// EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
// WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
// DISCLAIMED. IN NO EVENT SHALL OpenEmu Team BE LIABLE FOR ANY
// DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
// (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
// LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
// ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
// (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
// SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

import XCTest
@testable import OpenEmu

/// Uses an in-memory store, so nothing is written to the library itself.
@MainActor
final class OEDBRomTests: XCTestCase {
    
    private var database: OELibraryDatabase!
    private var context: NSManagedObjectContext!
    private var romsFolder: URL!
    
    override func setUp() async throws {
        database = try XCTUnwrap(OELibraryDatabase.default)
        romsFolder = try XCTUnwrap(database.romsFolderURL)
        let model = try XCTUnwrap(database.persistentStoreCoordinator?.managedObjectModel)
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil)
        context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        context.userInfo[OELibraryDatabase.libraryDatabaseUserInfoKey] = database
    }
    
    private func makeRom(_ path: String) -> OEDBRom {
        let rom = OEDBRom.createObject(in: context)
        rom.url = romsFolder.appendingPathComponent(path, isDirectory: false)
        return rom
    }
    
    func testGameSubfolderIsExclusive() {
        let rom = makeRom("Sony PlayStation/Some Game/Some Game.cue")
        _ = makeRom("Sony PlayStation/Some Game 2/Some Game 2.cue")
        XCTAssertEqual(rom.exclusiveSubfolder(in: romsFolder)?.path,
                       romsFolder.appendingPathComponent("Sony PlayStation/Some Game").standardized.path)
    }
    
    func testSharedFoldersAreNotExclusive() {
        // In the roms folder and in a system's folder
        XCTAssertNil(makeRom("Loose.cue").exclusiveSubfolder(in: romsFolder))
        XCTAssertNil(makeRom("Sony PlayStation/Loose.cue").exclusiveSubfolder(in: romsFolder))
        
        // In a folder with another game, until that one is deleted
        let first = makeRom("Sony PlayStation/My Games/First.cue")
        let second = makeRom("Sony PlayStation/My Games/Second.cue")
        XCTAssertNil(first.exclusiveSubfolder(in: romsFolder))
        context.delete(second)
        XCTAssertNotNil(first.exclusiveSubfolder(in: romsFolder))
        
        // Outside the library
        let outside = OEDBRom.createObject(in: context)
        outside.url = URL(fileURLWithPath: "/Volumes/Games/PlayStation/Game/Game.cue")
        XCTAssertNil(outside.exclusiveSubfolder(in: romsFolder))
    }
    
    func testRemoveMissingStatesRemovesAllOfThem() {
        let rom = makeRom("Nintendo/Game.nes")
        for index in 1...3 {
            let state = OEDBSaveState.createObject(in: context)
            state.name = "State \(index)"
            state.coreIdentifier = "test"
            state.location = "\(UUID().uuidString)/Missing.oesavestate"
            state.rom = rom
        }
        XCTAssertEqual(rom.saveStateCount, 3)
        rom.removeMissingStates()
        XCTAssertEqual(rom.saveStateCount, 0)
    }
    
    func testConsolidatingReportsFailureAndRestoresLock() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var file = folder.appendingPathComponent("Broken.cue", isDirectory: false)
        try Data("FILE \"Missing.bin\" BINARY\n  TRACK 01 MODE1/2352\n    INDEX 01 00:00:00\n".utf8).write(to: file)
        var values = URLResourceValues()
        values.isUserImmutable = true
        try file.setResourceValues(values)
        defer {
            values.isUserImmutable = false
            try? file.setResourceValues(values)
            try? FileManager.default.removeItem(at: folder)
        }
        
        let rom = OEDBRom.createObject(in: context)
        rom.url = file
        let location = rom.location
        XCTAssertThrowsError(try rom.consolidateFiles())
        XCTAssertEqual(rom.location, location)
        let locked = try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.isUserImmutableKey]).isUserImmutable
        XCTAssertEqual(locked, true)
    }
}
