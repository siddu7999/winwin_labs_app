import 'package:flutter/material.dart';

class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FF),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.thermostat, size: 28, color: Colors.black),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text("My Store", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                          Text("Equipment Management", style: TextStyle(fontSize: 12)),
                        ],
                      )
                    ],
                  ),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pushNamed(context, '/login'),
                        child: const Text("Login"),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.black,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: () => Navigator.pushNamed(context, '/signup'),
                        child: const Text("Sign Up"),
                      )
                    ],
                  )
                ],
              ),
              const SizedBox(height: 32),
              RichText(
  text: TextSpan(
    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.black),
    children: [
      const TextSpan(text: "Monitor Your\n"),
      TextSpan(
        text: "Environment",
        style: const TextStyle(color: Colors.blue),
      ),
    ],
  ),
),
              const SizedBox(height: 16),
              const Text(
                "Get real-time temperature and\nhumidity monitoring with instant\nalerts and comprehensive analytics.",
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 32),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.black,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 50),
                ),
                onPressed: () => Navigator.pushNamed(context, '/signup'),
                child: const Text("Get Started Free"),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                ),
                onPressed: () => Navigator.pushNamed(context, '/login'),
                child: const Text("I Have an Account"),
              ),
              const SizedBox(height: 32),
              const FeatureCard(
                icon: Icons.thermostat,
                title: "Real-time Monitoring",
                description: "Track temperature and humidity levels with precision sensors and instant updates."
              ),
              const FeatureCard(
                icon: Icons.notifications_active,
                title: "Smart Alerts",
                description: "Get notified immediately when conditions exceed your defined thresholds."
              ),
              const FeatureCard(
                icon: Icons.phone_iphone,
                title: "Mobile Optimized",
                description: "Access your data from anywhere with our mobile-first design and app."
              ),
              const FeatureCard(
                icon: Icons.security,
                title: "Enterprise-Grade Security",
                description: "Your data is protected with end-to-end encryption, two-factor authentication, and secure cloud infrastructure.",
                badges: [
                  "Two-Factor Authentication",
                  "End-to-End Encryption",
                  "Secure Cloud Storage",
                  "Regular Security Audits"
                ],
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}

class FeatureCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final List<String>? badges;

  const FeatureCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.badges,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 28, color: Colors.blue),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(description),
            if (badges != null) ...[
              const SizedBox(height: 12),
              ...badges!.map((badge) => Row(
                children: [
                  const Icon(Icons.verified_user, size: 16, color: Colors.green),
                  const SizedBox(width: 6),
                  Expanded(child: Text(badge)),
                ],
              )),
            ]
          ],
        ),
      ),
    );
  }
}