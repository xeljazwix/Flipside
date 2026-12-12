import 'package:flipside/core/onboarding/onboarding.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Onboarding.decide', () {
    test('a fresh install with nothing saved gets the onboarding', () {
      expect(Onboarding.decide(saved: null, hasData: false), OnboardingState.pending);
    });

    test('an update from a version without onboarding skips it', () {
      expect(Onboarding.decide(saved: null, hasData: true), OnboardingState.done);
    });

    test('leaving halfway brings it back, even with settings picked meanwhile', () {
      expect(Onboarding.decide(saved: 'pending', hasData: true), OnboardingState.pending);
    });

    test('once finished it never shows again', () {
      expect(Onboarding.decide(saved: 'done', hasData: false), OnboardingState.done);
      expect(Onboarding.decide(saved: 'done', hasData: true), OnboardingState.done);
    });

    test('an unknown saved value is treated like no value', () {
      expect(Onboarding.decide(saved: 'later', hasData: true), OnboardingState.done);
      expect(Onboarding.decide(saved: 'later', hasData: false), OnboardingState.pending);
    });
  });
}
