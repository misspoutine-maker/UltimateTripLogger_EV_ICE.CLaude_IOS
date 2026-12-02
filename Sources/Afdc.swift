import Foundation

struct AfdcStation: Identifiable {
    let id: Int
    let name: String
    let network: String
    let city: String
    let distanceKm: Double
    let dcFast: Int
    let level2: Int
    let connectors: [String]
    let maxKw: Double

    var detail: String {
        var parts: [String] = []
        if !network.isEmpty { parts.append(network) }
        if dcFast > 0 { parts.append("\(dcFast) DC") }
        if maxKw > 0 { parts.append("\(Int(maxKw)) kW") }
        if !connectors.isEmpty { parts.append(connectors.joined(separator: "/")) }
        parts.append(Fmt.km(distanceKm * 1000.0))
        return parts.joined(separator: " • ")
    }
}

enum AfdcClient {
    // Adresse du service (NLR, ex-NREL). Modifiable ici si elle change encore.
    static let baseURL = "https://developer.nlr.gov/api/alt-fuel-stations/v1/nearest.json"

    static var apiKey: String {
        let raw = UserDefaults.standard.string(forKey: "afdcKey") ?? ""
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var hasKey: Bool { return !apiKey.isEmpty }

    private static let networkNames: [String: String] = [
        "Tesla": "Tesla Supercharger",
        "Tesla Destination": "Tesla Destination",
        "eVgo Network": "EVgo",
        "ChargePoint Network": "ChargePoint",
        "Blink Network": "Blink",
        "COUCHE_TARD": "Circle K / Couche-Tard",
        "CIRCLE_K": "Circle K",
        "PETROCAN": "Petro-Canada",
        "BP_PULSE": "bp pulse",
        "SHELL_RECHARGE": "Shell Recharge",
        "HONEY_BADGER": "HoneyBadger",
        "ELECTRIC_ERA": "Electric Era",
        "FORD_CHARGE": "Ford Charge",
        "RIVIAN_ADVENTURE": "Rivian Adventure Network",
        "BCHYDRO": "BC Hydro",
        "MERCEDES_BENZ": "Mercedes-Benz HPC"
    ]

    private static let connectorNames: [String: String] = [
        "TESLA": "NACS",
        "J1772COMBO": "CCS",
        "CHADEMO": "CHAdeMO",
        "J1772": "J1772",
        "J3271": "MCS"
    ]

    static func networkLabel(_ raw: String) -> String {
        if raw.isEmpty { return "" }
        if let known = networkNames[raw] { return known }
        return raw.replacingOccurrences(of: "_", with: " ")
    }

    // Bornes publiques proches (rayon 10 miles, États-Unis et Canada)
    static func nearest(lat: Double, lng: Double, completion: @escaping ([AfdcStation]?) -> Void) {
        guard hasKey, !(lat == 0 && lng == 0), var comps = URLComponents(string: baseURL) else {
            completion(nil)
            return
        }
        comps.queryItems = [
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "latitude", value: String(lat)),
            URLQueryItem(name: "longitude", value: String(lng)),
            URLQueryItem(name: "radius", value: "10"),
            URLQueryItem(name: "fuel_type", value: "ELEC"),
            URLQueryItem(name: "status", value: "E"),
            URLQueryItem(name: "access", value: "public"),
            URLQueryItem(name: "country", value: "all"),
            URLQueryItem(name: "limit", value: "12")
        ]
        guard let url = comps.url else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        URLSession.shared.dataTask(with: request) { data, response, _ in
            var result: [AfdcStation]?
            if let http = response as? HTTPURLResponse, http.statusCode == 200, let data = data {
                result = parse(data)
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    private static func parse(_ data: Data) -> [AfdcStation]? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["fuel_stations"] as? [[String: Any]] else { return nil }
        var out: [AfdcStation] = []
        for d in list {
            let id = d["id"] as? Int ?? 0
            let name = d["station_name"] as? String ?? ""
            if name.isEmpty { continue }
            let net = networkLabel(d["ev_network"] as? String ?? "")
            let city = d["city"] as? String ?? ""
            var km = 0.0
            if let v = d["distance_km"] as? Double {
                km = v
            } else if let miles = d["distance"] as? Double {
                km = miles * 1.609344
            }
            let dc = d["ev_dc_fast_num"] as? Int ?? 0
            let l2 = d["ev_level2_evse_num"] as? Int ?? 0
            let rawConn = d["ev_connector_types"] as? [String] ?? []
            var conns: [String] = []
            for c in rawConn {
                if let nice = connectorNames[c], !conns.contains(nice) { conns.append(nice) }
            }
            var maxKw = 0.0
            if let units = d["ev_charging_units"] as? [[String: Any]] {
                for u in units {
                    guard let cs = u["connectors"] as? [String: Any] else { continue }
                    for (_, value) in cs {
                        if let c = value as? [String: Any], let kw = c["power_kw"] as? Double, kw > maxKw {
                            maxKw = kw
                        }
                    }
                }
            }
            out.append(AfdcStation(id: id, name: name, network: net, city: city, distanceKm: km,
                                   dcFast: dc, level2: l2, connectors: conns, maxKw: maxKw))
        }
        return out
    }
}
