# The Catalan of rails-i18n writes "10 de Gen". Months are lower case, and before a vowel "de" is
# "d'": "10 de gen.", "3 d'abr.". That depends on the month, so the format is worked out from the date.
in_catalan = ->(format) { ->(date, **) { format.sub("DE ", date.month.in?([4, 8, 10]) ? "d'" : "de ") } }

{
  ca: {
    date: {
      abbr_day_names: %w[dg. dl. dt. dc. dj. dv. ds.],
      abbr_month_names: [nil, "gen.", "febr.", "març", "abr.", "maig", "juny", "jul.", "ag.", "set.", "oct.", "nov.", "des."],
      day_names: %w[diumenge dilluns dimarts dimecres dijous divendres dissabte],
      formats: {
        day: in_catalan["%A, %-d DE %B"],
        default: "%-d/%-m/%Y",
        long: in_catalan["%-d DE %B de %Y"],
        month: "%B de %Y",
        short: in_catalan["%-d DE %b"],
        weekday: in_catalan["%a, %-d DE %b"]
      },
      month_names: [nil, "gener", "febrer", "març", "abril", "maig", "juny", "juliol", "agost", "setembre", "octubre", "novembre", "desembre"]
    },
    time: {
      formats: {
        default: in_catalan["%A, %-d DE %B de %Y, %H:%M"],
        hour: "%H:%M",
        long: in_catalan["%-d DE %B de %Y, %H:%M"],
        short: in_catalan["%-d DE %b, %H:%M"]
      }
    }
  },
  ja: {
    date: {
      formats: {
        day: "%-m月%-d日(%a)",
        long: "%Y年%-m月%-d日(%a)",
        month: "%Y年%-m月",
        short: "%-m月%-d日",
        weekday: "%-m月%-d日(%a)"
      }
    },
    time: {
      formats: {
        default: "%Y年%-m月%-d日(%a) %H:%M",
        hour: "%H:%M",
        long: "%Y年%-m月%-d日 %H:%M",
        short: "%-m月%-d日 %H:%M"
      }
    }
  }
}
