import XCTest

final class MyIISUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testScheduleGuestSmokeFlow() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITesting",
            "-ui_testing",
            "-enable_beta_sections", "NO",
            "-AppleLanguages", "(ru-RU)",
            "-AppleLocale", "ru_RU"
        ]
        app.launch()

        let guestButton = app.buttons["Продолжить без входа"]
        if guestButton.waitForExistence(timeout: 5) {
            guestButton.tap()
        }

        let scheduleTab = app.tabBars.buttons["Расписание"]
        XCTAssertTrue(scheduleTab.waitForExistence(timeout: 10), "Schedule must be the first available tab")
        scheduleTab.tap()

        let searchButton = app.buttons["Поиск расписания"]
        XCTAssertTrue(searchButton.waitForExistence(timeout: 10), "Schedule search must stay available")
        searchButton.tap()

        let groupMode = app.buttons["Группа"]
        let teacherMode = app.buttons["Преподаватель"]
        XCTAssertTrue(groupMode.waitForExistence(timeout: 5), "Group lookup mode is missing")
        XCTAssertTrue(teacherMode.waitForExistence(timeout: 5), "Teacher lookup mode is missing")
        attachScheduleScreenshot(app, name: "Schedule group search")
        XCTAssertTrue(app.textFields["schedule.search.field"].exists)
        XCTAssertFalse(app.buttons["Закрыть"].exists, "Search dismisses with a swipe")
        teacherMode.tap()
        attachScheduleScreenshot(app, name: "Schedule teacher search")
        groupMode.tap()

        let numberFinder = app.buttons["schedule.numberFinder.open"]
        for _ in 0 ..< 4 where !numberFinder.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(numberFinder.waitForExistence(timeout: 5))
        numberFinder.tap()
        XCTAssertTrue(app.buttons["schedule.numberFinder.digit.0"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.staticTexts["schedule.numberFinder.count"].exists
                || app.otherElements["schedule.numberFinder.directoryStatus"].exists
                || app.staticTexts["Загружаем справочник"].exists
        )
        for position in 0 ..< 6 {
            XCTAssertTrue(app.buttons["schedule.numberFinder.digit.\(position)"].exists)
        }
        attachScheduleScreenshot(app, name: "Schedule group number finder")
        app.buttons["Закрыть"].tap()
        XCTAssertTrue(groupMode.waitForExistence(timeout: 5))
        openNumberFinderByPullingDown(in: app)
        app.buttons["Закрыть"].tap()
        app.swipeDown()
        app.swipeDown()
        let field = app.textFields["schedule.search.field"]
        if field.exists {
            let handle = app.coordinate(withNormalizedOffset: .zero).withOffset(
                CGVector(dx: app.frame.midX, dy: field.frame.minY - 28)
            )
            handle.press(forDuration: 0.1, thenDragTo: app.coordinate(
                withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)
            ))
        }
        XCTAssertFalse(app.textFields["schedule.search.field"].exists)
        XCTAssertTrue(scheduleTab.waitForExistence(timeout: 5))
    }

    @MainActor
    private func openNumberFinderByPullingDown(in app: XCUIApplication) {
        let searchField = app.textFields["schedule.search.field"]
        let digitZero = app.buttons["schedule.numberFinder.digit.0"]
        for _ in 0 ..< 3 where !digitZero.exists {
            guard searchField.exists else { break }
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(
                CGVector(dx: app.frame.midX, dy: searchField.frame.midY)
            )
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(
            digitZero.waitForExistence(timeout: 5),
            "Pulling down at the top must open the number finder"
        )
    }

    @MainActor
    private func attachScheduleScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testPinnedGroupCanBeRenamedFromToolbar() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui_testing", "-has_completed_first_launch", "YES",
            "-services.schedule.pinnedGroups", "(420601)",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()
        let picker = app.buttons["schedulePinnedPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 20))
        picker.tap()
        XCTAssertTrue(app.staticTexts["Pinned groups"].waitForExistence(timeout: 5))
        let group = app.buttons["pinnedGroup_420601"]
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        group.press(forDuration: 1)
        let rename = app.buttons["Rename"]
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if let value = field.value as? String, !value.isEmpty, value != field.placeholderValue {
            field.tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count))
        }
        field.typeText("Ilya-3")
        app.alerts.buttons["Save"].tap()
        if !group.waitForExistence(timeout: 2), picker.exists {
            picker.tap()
        }
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        XCTAssertTrue(group.label.contains("Ilya-3 (420601)"), "Unexpected label: \(group.label)")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Pinned group renamed"
        attachment.lifetime = .keepAlways
        add(attachment)
        group.press(forDuration: 1)
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.tap()
        let remove = app.alerts.buttons["Remove name"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
    }

    @MainActor
    func testGenerateAppStoreScreenshots() throws {
        let app = makeScreenshotApp()
        app.launch()

        loginWithDemoAccount(app)

        XCTAssertFalse(app.tabBars.buttons["Профиль"].exists)
        selectTab(app, title: "Сервисы")
        openService(app, identifier: "serviceLink_profile")
        capture(app, name: "01_Profile")

        revealProfileContacts(app)
        capture(app, name: "02_ProfileContacts")
        goBackToServices(app)

        selectTab(app, title: "Пропуски")
        capture(app, name: "03_Attendance")

        selectTab(app, title: "Успеваемость")
        capture(app, name: "04_Rating")

        expandElement(app, identifier: "ratingDiscipline_gradebook_Базы данных")
        capture(app, name: "05_RatingExpandedSubject")

        selectTab(app, title: "Сервисы")
        capture(app, name: "06_Services")

        openService(app, identifier: "serviceLink_gradebook")
        expandElement(app, identifier: "gradebookMark_Математика")
        capture(app, name: "07_GradebookExpandedSubject")
        goBackToServices(app)

        openService(app, identifier: "serviceLink_study")
        capture(app, name: "08_Study")
        goBackToServices(app)

        openService(app, identifier: "serviceLink_dormitory", title: "Общежитие")
        capture(app, name: "09_Dormitory")
        goBackToServices(app)

        openService(app, identifier: "serviceLink_group")
        capture(app, name: "10_Group")
    }

    @MainActor
    private func makeScreenshotApp() -> XCUIApplication {
        let app = XCUIApplication()
        setupSnapshot(app, waitForAnimations: false)
        app.launchArguments += [
            "-UITesting",
            "-ui_testing",
            "-has_completed_first_launch", "YES",
            "-enable_beta_sections", "NO",
            "-show_tab_profile", "NO",
            "-show_tab_attendance", "YES",
            "-show_tab_rating", "YES",
            "-rating_view_open_count", "0",
            "-AppleLanguages", "(ru-RU)",
            "-AppleLocale", "ru_RU"
        ]
        app.launchEnvironment["UI_SCREENSHOT_MODE"] = "1"
        return app
    }

    @MainActor
    private func loginWithDemoAccount(_ app: XCUIApplication) {
        XCTContext.runActivity(named: "Login with demo account") { _ in
            let authenticatedTab = app.tabBars.buttons["Пропуски"]
            if authenticatedTab.waitForExistence(timeout: 10) {
                return
            }

            let usernameField = app.textFields["usernameField"]
            if !usernameField.waitForExistence(timeout: 3) {
                let signInButton = firstExistingSignInButton(in: app)
                XCTAssertTrue(signInButton.waitForExistence(timeout: 5), "Sign in button did not appear")
                signInButton.tap()
            }

            XCTAssertTrue(usernameField.waitForExistence(timeout: 10), "Username field did not appear")
            usernameField.tap()
            usernameField.typeText("demo")

            let passwordField = app.secureTextFields["passwordField"]
            XCTAssertTrue(passwordField.waitForExistence(timeout: 5), "Password field did not appear")
            passwordField.tap()
            passwordField.typeText("demo")

            let loginButton = app.buttons["loginButton"]
            XCTAssertTrue(loginButton.waitForExistence(timeout: 5), "Login button did not appear")
            loginButton.tap()

            XCTAssertTrue(
                authenticatedTab.waitForExistence(timeout: 20),
                "Authenticated tabs did not appear after demo login"
            )
            dismissSystemAlertsIfNeeded()
        }
    }

    @MainActor
    private func firstExistingSignInButton(in app: XCUIApplication) -> XCUIElement {
        let candidates = [
            app.buttons["homeSignInButton"],
            app.buttons["servicesSignInPrompt"],
            app.buttons["Войти в аккаунт"],
            app.buttons["Sign in"]
        ]

        return candidates.first(where: { $0.exists }) ?? candidates[0]
    }

    @MainActor
    private func selectTab(_ app: XCUIApplication, title: String) {
        XCTContext.runActivity(named: "Open tab: \(title)") { _ in
            let tabBar = app.tabBars.firstMatch
            XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "Tab bar is missing")

            let exactButton = tabBar.buttons[title]
            if exactButton.waitForExistence(timeout: 3) {
                exactButton.tap()
            } else {
                let predicate = NSPredicate(format: "label CONTAINS[c] %@", title)
                let matchingButton = tabBar.buttons.matching(predicate).firstMatch
                XCTAssertTrue(matchingButton.waitForExistence(timeout: 5), "Tab '\(title)' is missing")
                matchingButton.tap()
            }
            waitForUIToSettle()
        }
    }

    @MainActor
    private func revealProfileContacts(_ app: XCUIApplication) {
        XCTContext.runActivity(named: "Reveal profile contacts") { _ in
            let showButton = app.buttons["Показать"]
            if showButton.waitForExistence(timeout: 5) {
                showButton.tap()
                waitForUIToSettle()
            }
        }
    }

    @MainActor
    private func openService(_ app: XCUIApplication, identifier: String, title: String? = nil) {
        XCTContext.runActivity(named: "Open service: \(identifier)") { _ in
            var serviceLink = findServiceLink(app, identifier: identifier, title: title)
            if !serviceLink.waitForExistence(timeout: 5) {
                app.swipeUp()
                serviceLink = findServiceLink(app, identifier: identifier, title: title)
            }
            XCTAssertTrue(serviceLink.waitForExistence(timeout: 5), "Service link '\(identifier)' is missing")
            tap(serviceLink)
        }
    }

    @MainActor
    private func findServiceLink(_ app: XCUIApplication, identifier: String, title: String?) -> XCUIElement {
        let identifiedElement = element(app, identifier: identifier)
        guard let title else { return identifiedElement }
        if identifiedElement.exists { return identifiedElement }

        let button = app.buttons[title]
        if button.exists { return button }

        let staticText = app.staticTexts[title]
        if staticText.exists { return staticText }

        return identifiedElement
    }

    @MainActor
    private func expandElement(_ app: XCUIApplication, identifier: String) {
        XCTContext.runActivity(named: "Expand: \(identifier)") { _ in
            let expandable = element(app, identifier: identifier)
            XCTAssertTrue(expandable.waitForExistence(timeout: 10), "Expandable element '\(identifier)' is missing")
            tap(expandable)
            waitForUIToSettle()
        }
    }

    @MainActor
    private func goBackToServices(_ app: XCUIApplication) {
        XCTContext.runActivity(named: "Back to services") { _ in
            let labels = ["Сервисы", "Назад", "Back"]
            if let backButton = labels
                .map({ app.navigationBars.buttons[$0] })
                .first(where: { $0.waitForExistence(timeout: 1) }) {
                backButton.tap()
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
            }

            let servicesRootMarker = element(app, identifier: "serviceLink_gradebook")
            XCTAssertTrue(servicesRootMarker.waitForExistence(timeout: 5), "Services root did not reappear")
        }
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        XCTContext.runActivity(named: name) { activity in
            waitForUIToSettle()
            snapshot(name, timeWaitingForIdle: 0)

            let screenshot = XCUIScreen.main.screenshot()
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = name
            attachment.lifetime = .keepAlways
            activity.add(attachment)

            writeScreenshot(screenshot, name: name)
        }
    }

    @MainActor
    private func writeScreenshot(_ screenshot: XCUIScreenshot, name: String) {
        let fallbackDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenshots/ru-RU", isDirectory: true)
            .path
        let outputDirectory = ProcessInfo.processInfo.environment["SHOWCASE_SCREENSHOT_OUTPUT_DIR"]
            ?? fallbackDirectory
        let destinationDirectory = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        let destinationURL = destinationDirectory.appendingPathComponent("\(name).png")

        do {
            try FileManager.default.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
            try screenshot.pngRepresentation.write(to: destinationURL, options: .atomic)
        } catch {
            XCTFail("Failed to save screenshot '\(name)': \(error.localizedDescription)")
        }
    }

    @MainActor
    private func element(_ app: XCUIApplication, identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    @MainActor
    private func tap(_ element: XCUIElement) {
        if element.isHittable {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    @MainActor
    private func waitForUIToSettle() {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.2))
    }

    @MainActor
    private func dismissSystemAlertsIfNeeded() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alerts = springboard.alerts
        guard alerts.firstMatch.waitForExistence(timeout: 1.0) else { return }

        let alert = alerts.firstMatch
        let notNowRu = alert.buttons["Не сейчас"]
        let notNowEn = alert.buttons["Not Now"]
        if notNowRu.exists {
            notNowRu.tap()
        } else if notNowEn.exists {
            notNowEn.tap()
        } else {
            alert.buttons.element(boundBy: 0).tap()
        }
    }
}
