import Foundation

public struct SKUInput: Codable, Sendable {
    public let sku: String
    public let name: String
    public let dailyAvgDemand: Double
    public let dailyDemandStd: Double
    public let leadTimeDays: Double
    public let leadTimeStd: Double
    public let currentStock: Double
    public let serviceLevel: Double

    public init(
        sku: String,
        name: String,
        dailyAvgDemand: Double,
        dailyDemandStd: Double,
        leadTimeDays: Double,
        leadTimeStd: Double,
        currentStock: Double,
        serviceLevel: Double = 0.95
    ) {
        self.sku = sku
        self.name = name
        self.dailyAvgDemand = dailyAvgDemand
        self.dailyDemandStd = dailyDemandStd
        self.leadTimeDays = leadTimeDays
        self.leadTimeStd = leadTimeStd
        self.currentStock = currentStock
        self.serviceLevel = serviceLevel
    }

    enum CodingKeys: String, CodingKey {
        case sku
        case name
        case dailyAvgDemand = "daily_avg_demand"
        case dailyDemandStd = "daily_demand_std"
        case leadTimeDays = "lead_time_days"
        case leadTimeStd = "lead_time_std"
        case currentStock = "current_stock"
        case serviceLevel = "service_level"
    }
}

public struct SimulationOutput: Codable, Sendable {
    public let sku: String
    public let name: String
    public let p95LeadDemand: Double
    public let recommendedSafetyStock: Double
    public let reorderPoint: Double
    public let stockoutRiskCurrentPct: Double
    public let computeEngine: String
    public let elapsedMs: Double

    public init(
        sku: String,
        name: String,
        p95LeadDemand: Double,
        recommendedSafetyStock: Double,
        reorderPoint: Double,
        stockoutRiskCurrentPct: Double,
        computeEngine: String,
        elapsedMs: Double
    ) {
        self.sku = sku
        self.name = name
        self.p95LeadDemand = p95LeadDemand
        self.recommendedSafetyStock = recommendedSafetyStock
        self.reorderPoint = reorderPoint
        self.stockoutRiskCurrentPct = stockoutRiskCurrentPct
        self.computeEngine = computeEngine
        self.elapsedMs = elapsedMs
    }

    enum CodingKeys: String, CodingKey {
        case sku
        case name
        case p95LeadDemand = "p95_lead_demand"
        case recommendedSafetyStock = "recommended_safety_stock"
        case reorderPoint = "reorder_point"
        case stockoutRiskCurrentPct = "stockout_risk_current_pct"
        case computeEngine = "compute_engine"
        case elapsedMs = "elapsed_ms"
    }
}
