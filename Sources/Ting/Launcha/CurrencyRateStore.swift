// The live side of launcha's currency rates: the file beside Ting's other data and the one request to Frankfurter.
import Foundation
import TingCore

extension CurrencyRateStore {
    /// `currency-rates.json` in Application Support, or `<$TING_CONFIG>.currency-rates.json`.
    nonisolated static func defaultURL(environment: [String: String] = ProcessInfo.processInfo.environment,
                                       home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        AppPaths.ting(environment: environment, home: home).dataFile("currency-rates.json")
    }

    static func live(environment: [String: String]) -> CurrencyRateStore {
        CurrencyRateStore(file: defaultURL(environment: environment)) { try await Live.load($0) }
    }

    /// No cookies, no cache and no redirects: nothing but the fixed request goes out, and only to Frankfurter.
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
