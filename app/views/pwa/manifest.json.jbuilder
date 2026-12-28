json.name "Personal Blog Admin"
json.short_name "Blog Admin"
json.description "Admin for the personal blog's data and reports."

json.icons [
  {src: "/icon-192.png", type: "image/png", sizes: "192x192"},
  {src: "/icon-512.png", type: "image/png", sizes: "512x512"},
  {src: "/icon-maskable-512.png", type: "image/png", sizes: "512x512", purpose: "maskable"}
]

json.start_url "/"
json.display "standalone"
json.scope "/"
json.theme_color "#ffffff"
json.background_color "#f8fafc"

# So the pages opened most are one step from the installed app's icon.
json.shortcuts [
  {
    name: "Google insights",
    description: "What readers search Google for and find",
    url: google_insight_report_path
  },
  {
    name: "Mixpanel",
    description: "How readers find and read the blog",
    url: mixpanel_overview_path
  },
  {
    name: "Content report",
    description: "How each post is doing",
    url: content_report_path
  },
  {
    name: "Countries",
    description: "Where readers come from",
    url: country_report_path
  }
]
