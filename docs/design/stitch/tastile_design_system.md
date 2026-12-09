---
name: "Tastile — Seoul Dining Discovery"
description: "Clean, modern, warm-accented light-mode mobile design system for Tastile, a personalized Seoul restaurant recommendation app in Korean."
---

## Overview

Tastile is a personalized Seoul restaurant recommendation mobile app built for food lovers exploring neighborhoods across Seoul—from Euljiro and Seongsu to Hannam and Yeonnam. The interface is clean, airy, and modern, pairing crisp light surfaces with a warm, appetizing orange accent (`#D9480F`) that guides attention to map pins, top recommendations, and primary actions without overwhelming the map or restaurant photography.

- **Brand Personality:** Warm, trustworthy, curated, effortless.
- **Target Audience:** Seoul locals and travelers discovering tailored dining spots on mobile.
- **Design Style:** Modern Minimalism with clean tonal layering, generous breathing room, and tactile map/sheet interactions.

## Colors

The palette anchors on a warm, vibrant orange (`#D9480F`) for Tastile's signature map pins, active states, and key highlights, paired with accessible terracotta-orange primary roles and clean, warm-tinted light surfaces so map streets, neighborhood labels, and restaurant cards remain effortlessly legible.

- **Warm Orange (`warm-orange`):** Tastile's signature `#D9480F` brand accent used for numbered map pins, active navigation indicators, star ratings, and highlight badges.
- **Primary & Containers:** Accessible deep burnt-orange (`#A93200`) for high-contrast buttons and text links, with soft peach containers (`#FFEDE8`, `#FFDBD0`) for selected chips and subtle callouts.
- **Light Surfaces:** Crisp `#FFFFFF` cards and bottom sheets over `#FFF8F6` / `#FFF1ED` warm-white canvas layers, paired with deep espresso-charcoal ink (`#261814`) for primary text and `#5A4139` for secondary metadata.
- **Semantic Status:** Emerald-green (`#15803D`) for open/verified status, amber (`#D97706`) for rating stars, and crimson (`#BA1A1A`) for errors.

```yaml
colors:
  warm-orange: "#D9480F"
  on-warm-orange: "#0D0D0D"
  star-amber: "#E67700"
  status-open: "#15803D"
  light:
    primary: "#A93200"
    on-primary: "#FFFFFF"
    primary-container: "#D14307"
    on-primary-container: "#FFFBFF"
    secondary: "#98462A"
    on-secondary: "#FFFFFF"
    secondary-container: "#FD9573"
    on-secondary-container: "#752C12"
    tertiary: "#005AB4"
    on-tertiary: "#FFFFFF"
    tertiary-container: "#0073E1"
    on-tertiary-container: "#FEFCFF"
    error: "#BA1A1A"
    on-error: "#FFFFFF"
    error-container: "#FFDAD6"
    on-error-container: "#93000A"
    background: "#FFF8F6"
    on-background: "#261814"
    surface: "#FFF8F6"
    surface-dim: "#EFD4CC"
    surface-bright: "#FFF8F6"
    surface-container-lowest: "#FFFFFF"
    surface-container-low: "#FFF1ED"
    surface-container: "#FFE9E3"
    surface-container-high: "#FEE2DA"
    surface-container-highest: "#F8DDD5"
    on-surface: "#261814"
    surface-variant: "#FFDBD0"
    on-surface-variant: "#5A4139"
    outline: "#8E7067"
    outline-variant: "#E3BFB4"
    inverse-surface: "#3D2D28"
    inverse-on-surface: "#FFEDE8"
    inverse-primary: "#FFB59E"
    shadow: "#000000"
    scrim: "#000000"
```

## Typography

Tastile uses **Noto Sans KR** across headlines and body copy for crisp, balanced Hangul and Latin rendering on mobile screens, paired with **Red Hat Mono** for tabular numeric badges and map pin indices. Every display and headline level above `32px` includes a `-mobile` counterpart.

```yaml
typography:
  display-lg:
    fontFamily: "Noto Sans KR"
    fontSize: 36px
    fontWeight: 700
    lineHeight: 44px
    letterSpacing: -0.5px
  display-lg-mobile:
    fontFamily: "Noto Sans KR"
    fontSize: 28px
    fontWeight: 700
    lineHeight: 36px
    letterSpacing: -0.25px
  headline-lg:
    fontFamily: "Noto Sans KR"
    fontSize: 24px
    fontWeight: 700
    lineHeight: 32px
    letterSpacing: -0.25px
  headline-md:
    fontFamily: "Noto Sans KR"
    fontSize: 20px
    fontWeight: 700
    lineHeight: 28px
    letterSpacing: -0.15px
  title-lg:
    fontFamily: "Noto Sans KR"
    fontSize: 18px
    fontWeight: 600
    lineHeight: 24px
    letterSpacing: -0.1px
  title-md:
    fontFamily: "Noto Sans KR"
    fontSize: 16px
    fontWeight: 600
    lineHeight: 22px
    letterSpacing: 0px
  body-lg:
    fontFamily: "Noto Sans KR"
    fontSize: 15px
    fontWeight: 400
    lineHeight: 22px
    letterSpacing: 0px
  body-md:
    fontFamily: "Noto Sans KR"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  body-sm:
    fontFamily: "Noto Sans KR"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 16px
    letterSpacing: 0px
  label-lg:
    fontFamily: "Noto Sans KR"
    fontSize: 14px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0px
  label-md:
    fontFamily: "Noto Sans KR"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 16px
    letterSpacing: 0px
  label-sm:
    fontFamily: "Noto Sans KR"
    fontSize: 11px
    fontWeight: 500
    lineHeight: 14px
    letterSpacing: 0px
  mono-sm:
    fontFamily: "Red Hat Mono"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 16px
    letterSpacing: 0px
```

## Layout & Spacing

Designed mobile-first for `390px` viewports using a fluid single-column layout built on a strict `4px` / `8px` spacing scale. Page margins are `16px` (`gutter-md`) on mobile, with `12px`–`16px` gaps between list cards and `24px` (`gutter-lg`) between major sections. Bottom navigation sits fixed at the bottom (`64px` height) with matching bottom padding on scrollable content.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-12: 12px
  gutter-md: 16px
  gutter-lg: 24px
  gutter-xl: 32px
  section: 40px
  page-margin: 16px
```

## Elevation & Depth

Hierarchy relies on tonal surface layering (`surface` -> `surface-container-lowest` `#FFFFFF` cards) and subtle `1px` `outline-variant` hairlines rather than heavy drop shadows. Floating overlays—such as the map's top filter chip, numbered orange pins, and the draggable bottom sheet—use soft, diffused ambient shadows (`0 4px 16px rgba(38, 24, 20, 0.10)`) to lift cleanly above the Seoul map canvas.

## Shapes

Friendly, modern rounded geometry: `full` (`9999px`) for filter chips, numbered map pins, and pill badges; `lg` (`16px`) for restaurant cards and map preview frames; `xl` (`24px`) for the top corners of the draggable bottom sheet; and `md` (`12px`) for primary buttons and form inputs.

```yaml
rounded:
  sm: 6px
  DEFAULT: 10px
  md: 12px
  lg: 16px
  xl: 24px
  full: 9999px
```

## Motion & Micro-interaction

Interactions feel crisp and responsive. Button presses, chip toggles, and star rating taps respond in `120ms`, while the draggable bottom sheet and modal transitions settle in `260ms` with a smooth deceleration curve.

```yaml
motion:
  state-change:
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 260ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  surface-exit:
    duration: 180ms
    delay: 0ms
    timingFunction: cubic-bezier(0.3, 0, 1, 1)
```

## Voice & Content Strategy

All UI copy is written in natural, polite, concise Korean (`해요` / concise noun-phrase UI labels).

- **Tone of Voice:** Warm, helpful, appetizing, and uncluttered. Avoid stiff system jargon or overly verbose explanations.
- **Navigation & Labels:** Short, scannable Korean labels (`지도`, `내 리뷰`, `내 정보`, `내 취향 추천`, `인기순`, `리뷰 쓰기`).
- **Action Buttons:** Clear verb phrases (`리뷰 쓰기`, `리뷰 등록하기`, `로그인`, `회원가입`).
- **Numbers & Ratings:** Ratings use one decimal place (`4.8`), review counts use parentheses or `리뷰 128개`, and all numeric values use `tabular-nums`.

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Chip** → `@components/chip.html` — `chip-action`, `chip-input`, `chip-with-icon`
- **Input Field** → `@components/input-field.html` — `input-field-text`, `input-field-icon`
- **Typography** → `@components/typography.html` — `typography-display`, `typography-body`, `typography-label`
