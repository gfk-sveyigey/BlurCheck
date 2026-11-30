"""Stdlib research experiment, NOT a Swift/Core Image test or XCTest runner.
Independent discrete Gaussian truth checks local-scale identifiability with a
shared gain/channel offset. No performance/accuracy claim for the iOS app.
"""
import json
import math

SIDE = 48


def blur(image, sigma):
    if sigma == 0:
        return image[:]
    radius = math.ceil(3 * sigma)
    kernel = [math.exp(-x * x / (2 * sigma * sigma)) for x in range(-radius, radius + 1)]
    total = sum(kernel)
    kernel = [x / total for x in kernel]
    temp, result = [0.0] * len(image), [0.0] * len(image)
    for y in range(SIDE):
        for x in range(SIDE):
            temp[y * SIDE + x] = sum(weight * image[y * SIDE + min(SIDE - 1, max(0, x + dx))]
                                     for dx, weight in zip(range(-radius, radius + 1), kernel))
    for y in range(SIDE):
        for x in range(SIDE):
            result[y * SIDE + x] = sum(weight * temp[min(SIDE - 1, max(0, y + dy)) * SIDE + x]
                                       for dy, weight in zip(range(-radius, radius + 1), kernel))
    return result


def robust_loss(prediction, actual, indices):
    weights = [1.0] * len(indices)
    gain = offset = 0
    for _ in range(3):
        n = sum(weights)
        ma = sum(weight * prediction[i] for weight, i in zip(weights, indices)) / n
        mb = sum(weight * actual[i] for weight, i in zip(weights, indices)) / n
        variance = sum(weight * (prediction[i] - ma) ** 2 for weight, i in zip(weights, indices))
        if variance / n <= 0.00002:
            return None
        covariance = sum(weight * (prediction[i] - ma) * (actual[i] - mb) for weight, i in zip(weights, indices))
        gain = min(1.5, max(0, covariance / variance))
        offset = mb - gain * ma
        weights = [min(1, 0.025 / max(1e-6, abs(gain * prediction[i] + offset - actual[i]))) for i in indices]
    def huber(v):
        v = abs(v)
        return v * v / 0.05 if v <= 0.025 else v - 0.0125
    loss = 0
    for i in indices:
        loss += huber(gain * prediction[i] + offset - actual[i])
        for neighbor in (i + 1, i + SIDE):
            loss += 0.25 * huber(gain * (prediction[neighbor] - prediction[i]) - actual[neighbor] + actual[i])
    return loss / len(indices), gain


def run():
    source = [min(1, max(0, 0.5 + 0.16 * math.sin(x * 1.8) + 0.16 * math.cos(y * 1.3)
                      + 0.12 * math.sin(x * 0.39 + y * 0.21))) for y in range(SIDE) for x in range(SIDE)]
    scales = [0, 0.5, 1, 2, 3, 4, 6, 8]
    bank = {r: blur(source, r) for r in scales}
    patches = [[y * SIDE + x for y in range(1 + row * 15, min(47, 16 + row * 15), 2)
                for x in range(1 + column * 15, min(47, 16 + column * 15), 2)]
               for row in range(3) for column in range(3)]
    cases = []
    for radius, gain, offset in [(2, 1, 0), (4, 1, 0), (3, 0.65, 0.2)]:
        actual = [gain * v + offset for v in bank[radius]]
        best = []
        for patch in patches:
            fits = [(r, robust_loss(bank[r], actual, patch)) for r in scales]
            fits = [(r, f) for r, f in fits if f is not None and f[1] > 0.08]
            if fits:
                best.append(min(fits, key=lambda item: item[1][0])[0])
        cases.append({'truth_radius': radius, 'gain': gain, 'offset': offset,
                      'estimated_patch_radii': best, 'all_patches_recover_radius': bool(best) and all(r == radius for r in best)})
    # A constant target has zero fitted transmission. It must not provide blur
    # evidence even though arbitrary scale + a color offset can fit it exactly.
    mask = [0.2] * len(source)
    mask_evidence = any((fit := robust_loss(bank[r], mask, patch)) is not None and fit[1] > 0.08
                        for patch in patches for r in scales)
    gradient = [0.0] * len(source)
    for x in range(SIDE):
        radius = 1 + 3 * (x + 0.5) / SIDE
        column_image = blur(source, radius)
        for y in range(SIDE):
            gradient[y * SIDE + x] = column_image[y * SIDE + x]
    gradient_errors = []
    gradient_radii = []
    for patch in patches:
        fits = [(r, robust_loss(bank[r], gradient, patch)) for r in scales]
        fits = [(r, f) for r, f in fits if f is not None and f[1] > 0.08]
        if fits:
            radius = min(fits, key=lambda item: item[1][0])[0]
            expected = 1 + 3 * sum((i % SIDE + 0.5) / SIDE for i in patch) / len(patch)
            gradient_radii.append(radius)
            gradient_errors.append(abs(radius - expected))
    gradient_mae = sum(gradient_errors) / max(1, len(gradient_errors))
    output = {'scope': 'Python discrete-Gaussian mathematical prototype only; not Swift/Core Image validation',
              'cases': cases, 'opaque_mask_produces_blur_evidence': mask_evidence,
              'independent_gradient_patch_radii': gradient_radii, 'gradient_patch_radius_mae': gradient_mae}
    print(json.dumps(output, ensure_ascii=False, indent=2))
    if not all(c['all_patches_recover_radius'] for c in cases) or mask_evidence or len(gradient_errors) != 9 or gradient_mae > 1:
        raise SystemExit('Prototype assumptions failed')


if __name__ == '__main__':
    run()
