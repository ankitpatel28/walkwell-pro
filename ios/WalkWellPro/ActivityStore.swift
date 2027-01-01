import Foundation
import Combine
import CoreMotion
import CoreLocation
import HealthKit

struct WalkRecord: Identifiable, Codable {
    var id = UUID()
    var date: Date
    var distanceMeters: Double
    var duration: TimeInterval
    var steps: Int
    var coordinates: [Coordinate]
    struct Coordinate: Codable {
        var latitude: Double
        var longitude: Double
    }
}

@MainActor
final class ActivityStore: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var todaySteps = 0
    @Published var todayDistance = 0.0
    @Published var workoutSteps = 0
    @Published var workoutDistance = 0.0
    @Published var workoutDuration: TimeInterval = 0
    @Published var route: [CLLocationCoordinate2D] = []
    @Published var isTracking = false
    @Published var isPaused = false
    @Published var status = "Ready to move"
    @Published var history: [WalkRecord] = []

    private let pedometer = CMPedometer()
    private let locationManager = CLLocationManager()
    private let healthStore = HKHealthStore()
    private var workoutStart: Date?
    private var pausedDuration: TimeInterval = 0
    private var pauseStarted: Date?
    private var lastAcceptedLocation: CLLocation?
    private var timer: Timer?
    private var motionWalking = false
    private var lastPedometerSteps = 0
    private let historyKey = "walkwell.native.history.v1"

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.activityType = .fitness
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 4
        history = (try? JSONDecoder().decode([WalkRecord].self, from: UserDefaults.standard.data(forKey: historyKey) ?? Data())) ?? []
        refreshToday()
        requestHealthAccess()
    }

    var elapsed: TimeInterval {
        guard let start = workoutStart else { return 0 }
        let end = isPaused ? (pauseStarted ?? Date()) : Date()
        return max(0, end.timeIntervalSince(start) - pausedDuration)
    }

    var averagePace: String {
        guard workoutDistance > 20, elapsed > 0 else { return "—" }
        let seconds = Int(elapsed / (workoutDistance / 1000))
        return String(format: "%d:%02d /km", seconds / 60, seconds % 60)
    }

    func requestHealthAccess() {
        guard HKHealthStore.isHealthDataAvailable(),
              let steps = HKObjectType.quantityType(forIdentifier: .stepCount),
              let distance = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) else { return }
        healthStore.requestAuthorization(toShare: [], read: [steps, distance]) { [weak self] _, _ in
            self?.refreshTodayFromHealthKit()
        }
    }

    func refreshToday() {
        guard CMPedometer.isStepCountingAvailable() else {
            status = "Pedometer unavailable on this iPhone"
            return
        }
        let start = Calendar.current.startOfDay(for: Date())
        pedometer.queryPedometerData(from: start, to: Date()) { [weak self] data, error in
            DispatchQueue.main.async {
                guard let self, let data, error == nil else { return }
                self.todaySteps = data.numberOfSteps.intValue
                self.todayDistance = data.distance?.doubleValue ?? 0
            }
        }
        refreshTodayFromHealthKit()
    }

    private func refreshTodayFromHealthKit() {
        guard HKHealthStore.isHealthDataAvailable(),
              let stepsType = HKObjectType.quantityType(forIdentifier: .stepCount),
              let distanceType = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) else { return }
        let start = Calendar.current.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        let stepsQuery = HKStatisticsQuery(quantityType: stepsType, quantitySamplePredicate: predicate, options: .cumulativeSum) { [weak self] _, statistics, _ in
            let count = statistics?.sumQuantity()?.doubleValue(for: .count()) ?? 0
            DispatchQueue.main.async { self?.todaySteps = Int(count) }
        }
        let distanceQuery = HKStatisticsQuery(quantityType: distanceType, quantitySamplePredicate: predicate, options: .cumulativeSum) { [weak self] _, statistics, _ in
            let meters = statistics?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
            DispatchQueue.main.async { self?.todayDistance = meters }
        }
        healthStore.execute(stepsQuery)
        healthStore.execute(distanceQuery)
    }

    func startWorkout() {
        guard !isTracking else { return }
        guard CLLocationManager.locationServicesEnabled() else {
            status = "Enable Location Services in Settings"
            return
        }
        workoutStart = Date()
        pausedDuration = 0
        workoutSteps = 0
        workoutDistance = 0
        route = []
        lastAcceptedLocation = nil
        lastPedometerSteps = 0
        isTracking = true
        isPaused = false
        status = "Waiting for GPS and motion"
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
        if CMPedometer.isStepCountingAvailable() {
            pedometer.startUpdates(from: Date()) { [weak self] data, error in
                DispatchQueue.main.async {
                    guard let self, self.isTracking, !self.isPaused, let data, error == nil else { return }
                    let newSteps = data.numberOfSteps.intValue
                    let delta = max(0, newSteps - self.lastPedometerSteps)
                    self.lastPedometerSteps = newSteps
                    // Steps are only credited while GPS confirms a plausible walking pace.
                    if self.motionWalking && self.lastAcceptedLocation != nil {
                        self.workoutSteps += delta
                    }
                }
            }
        }
        startTimer()
    }

    func pauseWorkout() {
        guard isTracking, !isPaused else { return }
        isPaused = true
        pauseStarted = Date()
        pedometer.stopUpdates()
        locationManager.stopUpdatingLocation()
        status = "Workout paused"
    }

    func resumeWorkout() {
        guard isTracking, isPaused else { return }
        if let pauseStarted { pausedDuration += Date().timeIntervalSince(pauseStarted) }
        self.pauseStarted = nil
        isPaused = false
        lastAcceptedLocation = nil
        lastPedometerSteps = 0
        locationManager.startUpdatingLocation()
        if CMPedometer.isStepCountingAvailable() {
            pedometer.startUpdates(from: Date()) { [weak self] data, error in
                DispatchQueue.main.async {
                    guard let self, self.isTracking, !self.isPaused, let data, error == nil else { return }
                    let newSteps = data.numberOfSteps.intValue
                    let delta = max(0, newSteps - self.lastPedometerSteps)
                    self.lastPedometerSteps = newSteps
                    if self.motionWalking && self.lastAcceptedLocation != nil { self.workoutSteps += delta }
                }
            }
        }
        status = "Recording walk"
    }

    func finishWorkout() {
        guard isTracking else { return }
        pedometer.stopUpdates()
        locationManager.stopUpdatingLocation()
        timer?.invalidate()
        let record = WalkRecord(date: workoutStart ?? Date(),
                                distanceMeters: workoutDistance,
                                duration: elapsed,
                                steps: workoutSteps,
                                coordinates: route.map { .init(latitude: $0.latitude, longitude: $0.longitude) })
        if workoutDistance >= 30 { history.insert(record, at: 0); saveHistory() }
        isTracking = false
        isPaused = false
        workoutStart = nil
        status = workoutDistance >= 30 ? "Walk saved on this iPhone" : "Walk too short to save"
        refreshToday()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.objectWillChange.send() }
        }
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isTracking, !isPaused, let location = locations.last,
              location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 25 else { return }
        guard let previous = lastAcceptedLocation else {
            lastAcceptedLocation = location
            route.append(location.coordinate)
            status = "GPS locked — recording route"
            return
        }
        let delta = location.distance(from: previous)
        let seconds = location.timestamp.timeIntervalSince(previous.timestamp)
        guard seconds > 0, delta >= 3 else { return }
        let speed = delta / seconds
        // Reject stationary jitter and vehicle-like speeds. This is a heuristic, not a guarantee.
        guard (0.45...2.4).contains(speed) else {
            if speed > 2.4 { status = "Movement too fast — filtering possible vehicle travel" }
            return
        }
        workoutDistance += delta
        route.append(location.coordinate)
        lastAcceptedLocation = location
        motionWalking = true
        status = "Recording walk"
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.motionWalking = false }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        status = "GPS: " + error.localizedDescription
    }

    func clearHistory() {
        history = []
        saveHistory()
    }
}