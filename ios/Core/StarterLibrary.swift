import Foundation

// These are optional observation prompts, not certification forms.
extension Checklist {
    static let starters: [Checklist] = [
        Checklist(name: "Rental move-in / move-out", sections: [
            ChecklistSection(name: "Handover", items: "occupancy and date,keys and remotes,meter readings"),
            ChecklistSection(name: "Rooms", items: "walls and ceilings,flooring,doors and windows"),
            ChecklistSection(name: "Fixtures", items: "appliances,plumbing,lights"),
            ChecklistSection(name: "Closeout", items: "existing damage,cleanliness,tenant comments")
        ]),
        Checklist(name: "House condition walkthrough", sections: [
            ChecklistSection(name: "Exterior", items: "roof from ground,drainage,cladding and foundation"),
            ChecklistSection(name: "Interior", items: "walls and floors,windows and doors,moisture indicators"),
            ChecklistSection(name: "Services", items: "heating and cooling,visible plumbing,electrical fixtures"),
            ChecklistSection(name: "Notes", items: "access limitations,follow-up items")
        ]),
        Checklist(name: "Vehicle pre-purchase", sections: [
            ChecklistSection(name: "Identification", items: "VIN and mileage,maintenance records"),
            ChecklistSection(name: "Exterior", items: "body and glass,tires and wheels,visible corrosion"),
            ChecklistSection(name: "Mechanical", items: "fluids and leaks,brakes and steering,suspension"),
            ChecklistSection(name: "Operation", items: "warning indicators,lighting,road test observations")
        ]),
        Checklist(name: "Truck and trailer walkaround", sections: [
            ChecklistSection(name: "Cab", items: "mirrors and glass,indicators,safety equipment"),
            ChecklistSection(name: "Vehicle", items: "tires and wheels,lights and reflectors,visible leaks"),
            ChecklistSection(name: "Trailer", items: "coupling,lines and connections,load securement")
        ]),
        Checklist(name: "Construction deficiency list", sections: [
            ChecklistSection(name: "Project", items: "trade and location,plan reference"),
            ChecklistSection(name: "Workmanship", items: "fit and finish,damage,incomplete work"),
            ChecklistSection(name: "Follow-up", items: "responsible party,target date,verification")
        ]),
        Checklist(name: "Workplace safety walkthrough", sections: [
            ChecklistSection(name: "Access", items: "walkways,exits,signage"),
            ChecklistSection(name: "Work areas", items: "housekeeping,guards,protective equipment"),
            ChecklistSection(name: "Emergency", items: "first aid,fire equipment,spill supplies"),
            ChecklistSection(name: "Actions", items: "hazard location,owner and due date")
        ]),
        Checklist(name: "Heavy equipment condition", sections: [
            ChecklistSection(name: "Machine", items: "unit and hours,fluids and leaks,tires or tracks"),
            ChecklistSection(name: "Attachments", items: "retainers and pins,hoses,cylinders and wear"),
            ChecklistSection(name: "Operator station", items: "restraints and visibility,alarms and indicators,controls")
        ])
    ]
}

extension ReportDesign {
    static var presets: [(String, ReportDesign)] {
        [
            ("Field blue", ReportDesign(theme: .modern, accent: "#0066CE", layout: .featured)),
            ("Forest", ReportDesign(theme: .classic, accent: "#146653", layout: .grid, columns: 2)),
            ("Graphite", ReportDesign(theme: .minimal, accent: "#364152", layout: .stacked, columns: 1)),
            ("Workshop", ReportDesign(theme: .modern, accent: "#FFB020", layout: .grid, columns: 3)),
            ("Bordeaux", ReportDesign(theme: .classic, accent: "#892747", layout: .featured, columns: 2))
        ]
    }
}
