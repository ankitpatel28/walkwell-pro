import SwiftUI
import MapKit

struct DashboardView: View {
    @EnvironmentObject private var activity: ActivityStore
    @State private var goal = 8000

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { Text("TODAY'S STEPS").font(.caption.bold()).tracking(1.5); Spacer(); Image(systemName: "figure.walk") }
                            .foregroundStyle(.white.opacity(0.8))
                        Text(activity.todaySteps.formatted()).font(.system(size: 48, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        ProgressView(value: min(1, Double(activity.todaySteps) / Double(goal)))
                            .tint(Color(red: 0.72, green: 0.94, blue: 0.48))
                        HStack {
                            Text("\(Int(Double(activity.todaySteps) / Double(goal) * 100))% of \(goal.formatted()) goal")
                            Spacer()
                            Text("\(Int(activity.todayDistance / 1000 * 100) / 100) km")
                        }.font(.caption).foregroundStyle(.white.opacity(0.8))
                    }
                    .padding(20).background(Color(red: 0.07, green: 0.24, blue: 0.19), in: RoundedRectangle(cornerRadius: 24))

                    HStack(spacing: 12) {
                        metric("DISTANCE", value: String(format: "%.2f km", activity.todayDistance / 1000), icon: "point.topleft.down.to.point.bottomright.curvepath")
                        metric("GOAL", value: goal.formatted(), icon: "target")
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { Text("Walking workout").font(.headline); Spacer(); Text(activity.status).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.trailing) }
                        HStack(spacing: 0) {
                            workoutMetric("TIME", value: time(activity.elapsed))
                            workoutMetric("PACE", value: activity.averagePace)
                            workoutMetric("STEPS", value: activity.workoutSteps.formatted())
                        }
                        Map(initialPosition: .region(region), interactionModes: [.pan, .zoom]) {
                            if activity.route.count > 1 {
                                MapPolyline(coordinates: activity.route).stroke(.green, lineWidth: 5)
                            }
                            if let first = activity.route.first { Marker("Start", coordinate: first) }
                            if let last = activity.route.last { Marker("Current", coordinate: last).tint(.green) }
                        }
                        .frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 16))
                        HStack {
                            if !activity.isTracking {
                                Button { activity.startWorkout() } label: { Label("Start walk", systemImage: "play.fill").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                            } else {
                                Button { activity.isPaused ? activity.resumeWorkout() : activity.pauseWorkout() } label: { Label(activity.isPaused ? "Resume" : "Pause", systemImage: activity.isPaused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                                Button { activity.finishWorkout() } label: { Label("Finish", systemImage: "stop.fill").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                            }
                        }
                    }.padding(16).background(.white, in: RoundedRectangle(cornerRadius: 20))

                    VStack(alignment: .leading, spacing: 10) {
                        HStack { Text("Recent walks").font(.headline); Spacer(); if !activity.history.isEmpty { Button("Clear") { activity.clearHistory() }.font(.caption) } }
                        if activity.history.isEmpty {
                            Text("Your completed walks will appear here.").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 12)
                        } else {
                            ForEach(activity.history.prefix(10)) { walk in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(walk.date, style: .date).font(.subheadline.bold())
                                        Text("\(walk.steps.formatted()) steps · \(time(walk.duration))").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(String(format: "%.2f km", walk.distanceMeters / 1000)).font(.subheadline.bold())
                                }.padding(.vertical, 6)
                            }
                        }
                    }.padding(16).background(.white, in: RoundedRectangle(cornerRadius: 20))
                    Text("Daily steps use Apple's iPhone pedometer. GPS workout filtering is a best-effort estimate and cannot guarantee detection of every vehicle journey.").font(.caption2).foregroundStyle(.secondary)
                }.padding()
            }
            .background(Color(red: 0.95, green: 0.97, blue: 0.95))
            .navigationTitle("WalkWell Pro")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { activity.refreshToday() } label: { Image(systemName: "arrow.clockwise") } } }
        }
    }

    private var region: MKCoordinateRegion {
        let center = activity.route.last ?? CLLocationCoordinate2D(latitude: 23.0225, longitude: 72.5714)
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012))
    }
    private func metric(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) { Label(title, systemImage: icon).font(.caption.bold()).foregroundStyle(.secondary); Text(value).font(.title3.bold()) }
            .frame(maxWidth: .infinity, alignment: .leading).padding(15).background(.white, in: RoundedRectangle(cornerRadius: 18))
    }
    private func workoutMetric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(title).font(.caption2.bold()).foregroundStyle(.secondary); Text(value).font(.subheadline.bold()).lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func time(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        return String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
    }
}