import SwiftUI

struct AboutView: View {
    var body: some View {
        List {
            Section("The small circulation") {
                Text("The practice carries attention around a loop of points: down from the lower belly, up the back, over the crown, down the front, and back to the lower belly. Picture a small ball sliding from point to point as each is named. Don't force it along. If you lose your place, start again from the last point you heard.")
                Text("Every session ends by gathering at the lower belly and sinking attention to the soles of the feet. Teachers stress this ending, so the app never skips it.")
            }

            Section("The points") {
                ForEach(FocusPoint.allCases) { point in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(point.name) · \(point.plainName)").font(.subheadline.weight(.semibold))
                        Text(point.location).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }

            Section("What the app can notice") {
                Text("Your phone can tell how still you are, and count your breaths when it rests on your belly. AirPods can tell when your head drifts forward or tilts. An Apple Watch adds heart rate.")
                Text("None of these can tell where your attention is, or what you feel. The app coaches the body, and leaves the meditation to you.")
            }

            Section("Voices") {
                Text("The guide voices are computer-generated speech, made with Deepgram Aura voices on Cloudflare Workers AI. You can switch to your phone's own voice in session setup.")
            }

            Section("Background sounds") {
                Text("The sounds are made live on the phone, so they never loop. Each one has its own switch under Background sound. By default you hear a soft chord with a gentle heartbeat-like pulse (its notes are tuned a hair apart, so it pulses about 72 times a minute), and far underneath it a very quiet 6 Hz beat: binaural in headphones, a version for speakers without them.")
                Text("The chord also swells gently at a slow breathing pace, 6 times a minute to start. With your Apple Watch on, the heartbeat pulse settles slowly a little below your heart rate, never above 72 a minute. When Orbit can follow your breathing, the swell starts a bit slower than you breathe and eases toward 6, never faster than you. These are for comfort only: they don't measure, treat or change anything about your health.")
                Text("Studies on beats are mixed: some find small drops in anxiety, and brain recordings mostly don't show the brain following the beat. No study we found shows that water drops or other nature sounds deepen meditation. Treat every sound as something you may or may not like, and rate your sits: Your patterns shows which sounds go with your better ones.")
                Text("Keep the volume low. Don't use them while driving or operating anything. If you have epilepsy, a hearing condition or a heart condition, check with your doctor first.")
            }

            Section("Go gently") {
                Text("Relax rather than push. If you feel pressure in the head, dizziness, a racing heart or agitation, stop, open your eyes, and bring your attention down to your belly and the soles of your feet. Walk around if it helps.")
                Text("This app is for wellness and practice. It isn't medical advice and doesn't diagnose or treat anything. If you have a heart condition, a history of seizures or mental health concerns, check with your doctor, and consider learning from a teacher in person.")
            }
        }
        .navigationTitle("About & safety")
    }
}
