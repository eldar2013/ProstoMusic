import SwiftUI
import UIKit

struct OnboardingFlowView: View {
    let onFinish: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var stage = 0
    @State private var rocketVisible = false
    @State private var welcomeTextVisible = false
    @State private var nextVisible = false
    @State private var selectedPlan: String?
    @State private var showingFakePurchase = false
    @State private var showingJoke = false
    @State private var subscriptionStartedAt: Date?

    private var foreground: Color { colorScheme == .dark ? .white : .black }
    private var muted: Color { foreground.opacity(0.62) }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.035, green: 0.04, blue: 0.075), Color(red: 0.12, green: 0.10, blue: 0.19)]
                    : [Color.white, Color(red: 0.91, green: 0.94, blue: 1.0)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ).ignoresSafeArea()
            if stage == 0 {
                welcomePage.transition(.opacity)
            } else {
                subscriptionPage.transition(.move(edge: .trailing).combined(with: .opacity))
            }
            if showingJoke {
                Color.black.opacity(colorScheme == .dark ? 0.48 : 0.28)
                    .ignoresSafeArea().transition(.opacity)
                jokeDialog.padding(.horizontal, 30)
                    .transition(.scale(scale: 0.88).combined(with: .opacity)).zIndex(2)
            }
        }
        .animation(.spring(response: 0.48, dampingFraction: 0.86), value: stage)
        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: showingJoke)
        .onAppear {
            withAnimation(.spring(response: 0.95, dampingFraction: 0.72).delay(0.18)) { rocketVisible = true }
            withAnimation(.easeOut(duration: 0.72).delay(1.05)) { welcomeTextVisible = true }
            withAnimation(.easeIn(duration: 0.35).delay(2.0)) { nextVisible = true }
        }
        .sheet(isPresented: $showingFakePurchase) {
            fakePurchaseSheet
                .presentationDetents([.height(410)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
                .presentationBackground(.regularMaterial)
        }
    }

    private var welcomePage: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(uiImage: UIImage(named: "AppIcon") ?? UIImage(systemName: "music.note")!)
                .resizable().scaledToFit().frame(width: 210, height: 210)
                .clipShape(RoundedRectangle(cornerRadius: 46, style: .continuous))
                .shadow(color: .orange.opacity(0.25), radius: 30, y: 12)
                .offset(y: rocketVisible ? 0 : 520)
                .opacity(rocketVisible ? 1 : 0.3)
            if welcomeTextVisible {
                VStack(spacing: 12) {
                    Text("Привет, я рад, что ты тут!")
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                    Text("Слушай свою любимую музыку бесплатно!")
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                        .foregroundStyle(muted).multilineTextAlignment(.center)
                }
                .foregroundStyle(foreground).padding(.top, 30)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            Spacer()
            if nextVisible {
                Button {
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.88)) { stage = 1 }
                    startSubscriptionTimer()
                } label: {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 21, weight: .semibold)).foregroundStyle(foreground)
                        .frame(width: 64, height: 64)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().stroke(foreground.opacity(0.18), lineWidth: 1))
                        .shadow(color: foreground.opacity(0.08), radius: 18, y: 8)
                }
                .buttonStyle(.plain).transition(.opacity).padding(.bottom, 28)
            }
        }
        .padding(.horizontal, 28)
    }

    private var subscriptionPage: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 35)
            Image(systemName: "music.note").font(.system(size: 42, weight: .medium))
                .foregroundStyle(.orange).padding(.bottom, 22)
            Text("ProstoMusic Premium")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(foreground).multilineTextAlignment(.center)
            Text("Выбери подписку, чтобы продолжить")
                .font(.system(size: 16, weight: .medium)).foregroundStyle(muted)
                .multilineTextAlignment(.center).padding(.top, 10)
            VStack(spacing: 13) {
                planButton(title: "1 месяц", price: "149 ₽", detail: "Подписка на месяц")
                planButton(title: "3 месяца", price: "359 ₽", detail: "Выгоднее на три месяца")
            }.padding(.top, 34)
            Button("Восстановить покупки") { }
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(muted).padding(.top, 24)
            Spacer()
            Text("Покупки здесь демонстрационные. Списание средств не производится.")
                .font(.system(size: 11)).foregroundStyle(muted.opacity(0.8))
                .multilineTextAlignment(.center).padding(.bottom, 28)
        }
        .padding(.horizontal, 25)

    }

    private func planButton(title: String, price: String, detail: String) -> some View {
        Button {
            selectedPlan = title
            showingFakePurchase = true
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(size: 18, weight: .bold, design: .rounded))
                    Text(detail).font(.system(size: 13)).foregroundStyle(muted)
                }
                Spacer()
                Text(price).font(.system(size: 20, weight: .bold, design: .rounded))
            }
            .foregroundStyle(foreground).padding(.horizontal, 19).padding(.vertical, 18)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(foreground.opacity(0.13), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var fakePurchaseSheet: some View {
        VStack(spacing: 0) {
            Capsule().fill(foreground.opacity(0.18)).frame(width: 36, height: 5).padding(.top, 10)
            HStack(spacing: 12) {
                Image(uiImage: UIImage(named: "AppIcon") ?? UIImage(systemName: "music.note")!)
                    .resizable().scaledToFit().frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("ProstoMusic").font(.system(size: 17, weight: .semibold))
                    Text("Подписка · \(selectedPlan ?? "Тариф")")
                        .font(.system(size: 13)).foregroundStyle(muted)
                }
                Spacer()
            }
            .foregroundStyle(foreground).padding(.top, 26)
            Divider().padding(.vertical, 20)
            Text("Подтверждение покупки")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(foreground)
            Text(selectedPlan == "1 месяц" ? "149 ₽" : "359 ₽")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(foreground).padding(.top, 8)
            Text("Демо-окно. Деньги не списываются.")
                .font(.system(size: 13)).foregroundStyle(muted)
                .multilineTextAlignment(.center).padding(.top, 8)
            Spacer(minLength: 22)
            HStack(spacing: 12) {
                Button("Отмена") { showingFakePurchase = false }
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(.ultraThinMaterial, in: Capsule())
                Button("Подтвердить") { showingFakePurchase = false }
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(foreground, in: Capsule())
                    .foregroundStyle(colorScheme == .dark ? .black : .white)
            }
            .font(.system(size: 15, weight: .semibold))
            .buttonStyle(.plain).padding(.bottom, 28)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .preferredColorScheme(colorScheme)
    }

    private var jokeDialog: some View {
        VStack(spacing: 14) {
            Image(systemName: "face.smiling").font(.system(size: 34, weight: .medium)).foregroundStyle(.orange)
            Text("Это шутка!").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(foreground)
            Text("Слушай музыку бесплатно").font(.system(size: 16, weight: .medium))
                .foregroundStyle(muted).multilineTextAlignment(.center)
            Button {
                showingJoke = false
                showingFakePurchase = false
                onFinish()
            } label: {
                Text("ОК").font(.system(size: 17, weight: .semibold)).foregroundStyle(foreground)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(foreground.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(.plain).padding(.top, 5)
        }
        .padding(24).frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(foreground.opacity(0.2), lineWidth: 1))
        .shadow(color: .black.opacity(0.2), radius: 35, y: 18)
    }

    private func startSubscriptionTimer() {
        let start = Date()
        subscriptionStartedAt = start
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard subscriptionStartedAt == start else { return }
            showingFakePurchase = false
            withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { showingJoke = true }
        }
    }
}
