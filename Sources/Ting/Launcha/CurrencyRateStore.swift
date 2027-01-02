// The live side of launcha's rates: the files beside Ting's other data and the one request of each source, Frankfurter
// for currencies and CoinLore for coins.
import Foundation
import TingCore

extension ExchangeRateStores {
    /// `currency-rates.json` and `coin-rates.json` in Application Support, or `<$TING_CONFIG>.currency-rates.json` and
    /// `<$TING_CONFIG>.coin-rates.json`.
    static func live(environment: [String: String]) -> ExchangeRateStores {
        let paths = AppPaths.ting(environment: environment, home: FileManager.default.homeDirectoryForCurrentUser)
        return ExchangeRateStores(
            currencies: CurrencyRateStore(file: paths.dataFile("currency-rates.json")) { try await Live.load($0) },
            coins: CoinRateStore(file: paths.dataFile("coin-rates.json")) { try await Live.load($0) })
    }

    /// No cookies, no cache and no redirects: nothing but the fixed request goes out, and only to its source.
    private enum Live {
        static let session: URLSession = {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.httpCookieStorage = nil
            configuration.urlCache = nil
            configuration.timeoutIntervalForResource = 15
            return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        }()

        static func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
            let (bytes, response) = try await session.bytes(for: request)
            defer { bytes.task.cancel() }
            var data = Data()
            for try await byte in bytes {
                guard data.count < CurrencyRateStore.maxResponseSize else { throw CurrencyRates.Problem.tooLarge }
                data.append(byte)
            }
            return (data, response)
        }

        final class NoRedirects: NSObject, URLSessionTaskDelegate {
            func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
                completionHandler(nil)
            }
        }
    }
}
