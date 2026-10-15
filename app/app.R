# ForD interactive map: forest biomass loss records by driver.
# Runs in the browser via Shinylive. The GitHub Action in
# .github/workflows/deploy-app.yml copies ForD.csv into this folder, builds the
# app and publishes it to GitHub Pages. To run locally: shiny::runApp("app")

library(shiny)
library(bslib)
library(leaflet)
library(htmltools)

# ── Data ──────────────────────────────────────────────────────────────────────

# ForD.csv sits beside app.R in the deployed build; locally, read the repo copy
data_path <- if (file.exists("ForD.csv")) "ForD.csv" else "../ForD.csv"
ford <- read.csv(data_path, na.strings = c("", "NA"))

# Driver order, labels and colours match the manuscript's global drivers map.
# "other" is not mapped; drivers with no records are dropped below.
drivers <- data.frame(
  group = c(
    "storms", "heat and drought", "wildfire", "biotic disturbance",
    "permafrost thaw", "logging & forestry", "fuelwood harvest",
    "shifting agriculture", "long-term agriculture", "mining & energy",
    "settlements & infrastructure"
  ),
  label = c(
    "Storms", "Heat & Drought", "Wildfire", "Biotic Disturbance",
    "Permafrost Thaw", "Logging & Forestry", "Fuelwood Harvest",
    "Shifting Agriculture", "Long-term Agriculture", "Mining & Energy",
    "Settlements & Infrastructure"
  ),
  color = c(
    "#c1a23b", "#b36122", "#960000", "#d03c50", "#f296a3", "#5a0075",
    "#474ca8", "#006ddb", "#328e78", "#fff645", "#6ef3ff"
  )
)

ford <- ford[ford$DriverGroup %in% drivers$group, ]
drivers$n <- as.vector(table(factor(ford$DriverGroup, levels = drivers$group)))
drivers <- drivers[drivers$n > 0, ]

# Link for one record's source: real DOIs normalised to https://doi.org/,
# other URLs linked as "Source", missing values omitted
source_link <- function(x) {
  if (is.na(x)) return("")
  doi <- sub("^https?://(dx\\.)?doi\\.org/", "", x)
  if (grepl("^10\\.", doi)) {
    url <- paste0("https://doi.org/", doi)
    text <- paste("DOI:", doi)
  } else if (grepl("^https?://", x)) {
    url <- x
    text <- "Source"
  } else {
    return("")
  }
  sprintf('<a href="%s" target="_blank" rel="noopener">%s</a>',
          htmlEscape(url, attribute = TRUE), htmlEscape(text))
}

record_html <- function(key, doi, precision) {
  study <- if (is.na(key)) "Unnamed study" else htmlEscape(key)
  prec <- if (is.na(precision)) "not recorded" else htmlEscape(precision)
  link <- source_link(doi)
  paste0(
    "<b>", study, "</b>", if (nzchar(link)) paste0("<br>", link),
    "<br><small>Coordinate precision: ", prec, "</small>"
  )
}

# Records sharing a site and driver would stack as identical markers, hiding
# all but one popup, so they are merged into one marker. Identical entries
# (e.g. repeat records from one study) are listed once with a count.
ford$record <- mapply(record_html, ford$primary.citation.key,
                      ford$primary.citation.doi, ford$coordinate.precision)
sites <- aggregate(
  record ~ DriverGroup + lat + long, data = ford,
  FUN = function(r) {
    n <- table(factor(r, levels = unique(r)))
    counts <- ifelse(n > 1, paste0("<br><small>", n, " records</small>"), "")
    paste(paste0(names(n), counts), collapse = "<hr>")
  }
)
names(sites)[names(sites) == "record"] <- "records"
sites$popup <- paste0(
  "<b style='color:#555'>",
  drivers$label[match(sites$DriverGroup, drivers$group)], "</b><br>",
  sites$records
)

# ── UI ────────────────────────────────────────────────────────────────────────

# Checkbox label: colour swatch, driver name and record count
driver_choice <- function(label, color, n) {
  tags$span(
    tags$span(style = sprintf(
      "display:inline-block;width:12px;height:12px;margin-right:6px;
       background:%s;border:1px solid #333;vertical-align:-1px;", color
    )),
    label, tags$span(style = "color:#777;", sprintf("(%d)", n))
  )
}

ui <- page_sidebar(
  title = "ForD: Global Forest Disturbance Database",
  sidebar = sidebar(
    width = 300,
    tags$strong("Drivers"),
    div(
      class = "d-flex gap-2",
      actionButton("all", "All", class = "btn-sm btn-outline-secondary"),
      actionButton("none", "None", class = "btn-sm btn-outline-secondary")
    ),
    checkboxGroupInput(
      "drivers", label = NULL,
      choiceNames = unname(Map(driver_choice, drivers$label, drivers$color,
                               drivers$n)),
      choiceValues = drivers$group,
      selected = drivers$group
    ),
    textOutput("n_shown"),
    tags$hr(),
    tags$small(
      tags$p(
        "Documented intermediate- to high-severity forest biomass loss",
        "events since 2000, compiled from the primary literature. Click a",
        "point for its source study. Records with driver \"other\" are",
        "not shown."
      ),
      tags$p(
        "Data and citation: ",
        tags$a("github.com/EcoClimLab/ForD",
               href = "https://github.com/EcoClimLab/ForD",
               target = "_blank")
      )
    )
  ),
  leafletOutput("map", height = "100%")
)

# ── Server ────────────────────────────────────────────────────────────────────

server <- function(input, output, session) {

  output$map <- renderLeaflet({
    m <- leaflet(options = leafletOptions(minZoom = 2, worldCopyJump = TRUE)) |>
      addProviderTiles(providers$Esri.WorldGrayCanvas) |>
      setView(lng = 10, lat = 25, zoom = 2)
    # One layer group per driver so each can be shown or hidden
    for (i in seq_len(nrow(drivers))) {
      d <- sites[sites$DriverGroup == drivers$group[i], ]
      m <- addCircleMarkers(
        m, lng = d$long, lat = d$lat, group = drivers$group[i],
        radius = 5, color = "#333333", weight = 0.8, opacity = 0.9,
        fillColor = drivers$color[i], fillOpacity = 0.85,
        popup = d$popup, popupOptions = popupOptions(maxHeight = 300)
      )
    }
    m
  })

  # Show checked drivers, hide the rest (no selection hides all)
  observe({
    proxy <- leafletProxy("map")
    for (g in drivers$group) {
      if (g %in% input$drivers) showGroup(proxy, g) else hideGroup(proxy, g)
    }
  })

  observeEvent(input$all, {
    updateCheckboxGroupInput(session, "drivers", selected = drivers$group)
  })
  observeEvent(input$none, {
    updateCheckboxGroupInput(session, "drivers", selected = character(0))
  })

  output$n_shown <- renderText({
    n <- sum(drivers$n[drivers$group %in% input$drivers])
    sprintf("Showing %d of %d records", n, sum(drivers$n))
  })
}

shinyApp(ui, server)
