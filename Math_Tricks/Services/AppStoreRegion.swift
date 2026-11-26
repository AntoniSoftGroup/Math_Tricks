import StoreKit

@MainActor
enum AppStoreRegion {
    private enum Policy { case pending, mainlandChina, standard }

    private static var policy = Policy.pending
    // Resolve once per launch before any of the regional services can start.
    private static let lookup = Task { @MainActor in
        let countryCode = AppConstants.simulateMainlandChinaStorefront ? "CHN" : await currentCountryCode()
        policy = countryCode == "CHN" ? .mainlandChina : .standard
    }

    static var isMainlandChina: Bool { policy == .mainlandChina }
    static var allowsServices: Bool { policy == .standard }

    static func resolve() async {
        await lookup.value
    }

    private static func currentCountryCode() async -> String? {
        let (results, result) = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let storefront = Task {
            if let countryCode = await Storefront.current?.countryCode { result.yield(countryCode) }
            result.finish()
        }
        let timeout = Task {
            do { try await Task.sleep(nanoseconds: 2_000_000_000) }
            catch { return }
            result.finish()
        }
        defer { storefront.cancel(); timeout.cancel() }

        // Cancellation of StoreKit must not delay startup after the deadline.
        var iterator = results.makeAsyncIterator()
        return await iterator.next()
    }
}
