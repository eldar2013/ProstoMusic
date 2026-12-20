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
    private var purchaseBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.075, green: 0.075, blue: 0.085)
            : Color(red: 0.985, green: 0.985, blue: 1.0)
    }
    private var purchaseCardBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.13, green: 0.13, blue: 0.15)
            : Color.white
    }
    private var selectedPrice: String { "1.80 $" }

    private var appLogo: UIImage {
        if let url = Bundle.main.url(
            forResource: "Без названия19_20261216183453",
            withExtension: "png"
        ), let image = UIImage(contentsOfFile: url.path) {
            return image
        }
        return UIImage(systemName: "music.note")!
    }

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
        .overlay {
            if showingFakePurchase {
                fakePurchaseOverlay
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
    }

    private var welcomePage: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(uiImage: appLogo)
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
            Image(uiImage: appLogo)
                .resizable().scaledToFit().frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.bottom, 22)
            Text("ProstoMusic Premium")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(foreground).multilineTextAlignment(.center)
            Text("Выбери подписку, чтобы продолжить")
                .font(.system(size: 16, weight: .medium)).foregroundStyle(muted)
                .multilineTextAlignment(.center).padding(.top, 10)
            VStack(spacing: 7) {
                Label("ДЕМОНСТРАЦИЯ", systemImage: "info.circle.fill")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(.orange)
                Text("Подписка пока не подключена к App Store. Это макет экрана: реальные платежи не принимаются, деньги не списываются, подписка не оформляется и автопродления нет.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(15)
            .frame(maxWidth: .infinity)
            .background(.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.orange.opacity(0.22), lineWidth: 1))
            .padding(.top, 22)
            VStack(spacing: 13) {
                planButton(title: "1 месяц", price: "149 ₽", detail: "Подписка на месяц")
                planButton(title: "3 месяца", price: "359 ₽", detail: "Выгоднее на три месяца")
            }.padding(.top, 34)
            Button("Восстановить покупки") { }
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(muted).padding(.top, 24)
                .disabled(true)
            Spacer()
            Text("Демо-цены указаны только для примера. Никаких покупок или подписок эта страница не создаёт.")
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

    private var fakePurchaseOverlay: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.66)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { }

                VStack(spacing: 0) {
                    HStack {
                        Button {
                            showingFakePurchase = false
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 23, weight: .medium))
                                .foregroundStyle(.white)
                                .frame(width: 56, height: 56)
                                .background(Color(red: 0.25, green: 0.25, blue: 0.27), in: Circle())
                                .overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Spacer()
                        Text("Демо покупки")
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Color.clear.frame(width: 56, height: 56)
                    }
                    .padding(.horizontal, 30)
                    .padding(.top, 24)

                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            Image(uiImage: appLogo)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 132, height: 132)
                                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                                .padding(.top, 28)

                            Text("Демонстрация оформления")
                                .font(.system(size: 27, weight: .semibold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(.top, 24)

                            HStack(spacing: 8) {
                                Text("ProstoMusic")
                                    .font(.system(size: 23, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.78))
                                Text("6+")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.72))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.55), lineWidth: 1))
                            }
                            .padding(.top, 8)

                            Text("Макет интерфейса, не App Store")
                                .font(.system(size: 20))
                                .foregroundStyle(Color.white.opacity(0.58))
                                .padding(.top, 8)

                            VStack(alignment: .leading, spacing: 0) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(selectedPrice)
                                        .font(.system(size: 32, weight: .semibold))
                                        .foregroundStyle(.white)
                                    Text("Единовременный платеж")
                                        .font(.system(size: 21))
                                        .foregroundStyle(Color.white.opacity(0.58))
                                }
                                .padding(.horizontal, 24)
                                .padding(.top, 22)
                                .padding(.bottom, 20)

                                Divider().overlay(.white.opacity(0.10)).padding(.horizontal, 24)

                                HStack(spacing: 12) {
                                    Text("Вы приобретаете лицензию. См. сведения о лицензии.")
                                        .font(.system(size: 17))
                                        .foregroundStyle(.white)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.38))
                                }
                                .padding(.horizontal, 24)
                                .padding(.vertical, 20)

                                Divider().overlay(.white.opacity(0.10)).padding(.horizontal, 24)

                                Text("Платёжные данные не запрашиваются. Реального списания и оформления подписки нет.")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.72))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 24)
                                    .padding(.vertical, 20)
                            }
                            .background(Color(red: 0.19, green: 0.19, blue: 0.20), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                            .padding(.top, 28)
                            .padding(.horizontal, 28)
                        }
                        .padding(.bottom, 20)
                    }

                    HStack(spacing: 12) {
                        Image(systemName: "button.programmable")
                            .font(.system(size: 39, weight: .regular))
                            .foregroundStyle(Color(red: 0.20, green: 0.58, blue: 1.0))
                        Text("Это демонстрация. Подтверждать оплату не нужно.")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 18)
                    .padding(.bottom, max(proxy.safeAreaInsets.bottom, 24) + 12)
                }
                .frame(maxWidth: .infinity)
                .frame(height: proxy.size.height * 0.72)
                .background(Color(red: 0.105, green: 0.105, blue: 0.11))
                .clipShape(UnevenRoundedRectangle(
                    topLeadingRadius: 38,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 38,
                    style: .continuous
                ))
                .overlay(alignment: .top) {
                    UnevenRoundedRectangle(
                        topLeadingRadius: 38,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 38,
                        style: .continuous
                    )
                    .stroke(.white.opacity(0.07), lineWidth: 1)
                }
                .padding(.horizontal, 3)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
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