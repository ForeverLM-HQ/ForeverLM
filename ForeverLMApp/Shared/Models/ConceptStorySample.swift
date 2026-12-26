#if DEBUG
import Foundation

/// A small story for the tests and the screenshots: three chapters, sections, two rows side by
/// side under one card, a figure with parts to look at, a drawing with a control, and four steps
/// down in one place.
enum ConceptStorySample {
    static let files: [(path: String, text: String)] = [
        (ConceptStory.fileName, json), ("drawings.js", drawings), ("figure.svg", figure),
        ("index.html", "<!doctype html><title>How a cell makes ATP</title><p>How a cell makes ATP</p>"),
    ]

    private static func card(_ id: String, _ title: String, _ words: [String], heading: String? = nil, drawing: String = "wheel",
                             rows: [ConceptStory.Row]? = nil) -> ConceptStory.Card {
        ConceptStory.Card(id: id, title: title, heading: heading, words: words, drawing: drawing, source: "ch1?page=3", rows: rows)
    }

    static let story: ConceptStory = {
        let measured = ConceptStory.Row(id: "row-measured", name: "How the voltage is measured", cards: [
            card("dyes", "Dyes that follow the voltage", ["A dye with a positive charge collects where the inside is negative."], drawing: "cells", rows: [
                ConceptStory.Row(id: "row-limits", name: "When a dye misleads", cards: [
                    card("quench", "Too much dye dims itself", ["Packed closely, the dye molecules absorb each other's light."], drawing: "cells"),
                ]),
            ]),
            card("electrodes", "An electrode in one mitochondrion", ["A few groups have measured it directly, with a very thin electrode."]),
        ])
        var figure = ConceptStory.Card(id: "fig-1", title: "The motor, as measured", words: [
            "This is the whole motor.", "The ring at the bottom turns.",
        ], image: "figure.svg", views: [[0, 0, 600, 400], [150, 220, 300, 180]], marks: [nil, [210, 270, 180, 70]], source: "ch1?figure=1")
        figure.links = [ConceptStory.Link(title: "Study: a first measurement of the ring", url: "https://foreverlm.com/open/source/src_2")]
        var control = card("speed", "How fast it turns", ["At full speed the ring turns more than a hundred times a second."], heading: "A Turning Motor", drawing: "motor")
        control.added = true
        let first = [
            card("gradient", "Protons are pumped out", ["The chain of proteins in the membrane pumps protons out.", "So there are more protons outside than inside."],
                 heading: "A Charged Membrane", drawing: "cells"),
            card("voltage", "The membrane is charged", ["The inside is negative and the outside positive, about 160 millivolts apart."],
                 heading: "A Charged Membrane", rows: [measured, ConceptStory.Row(id: "row-figures", name: "Figures from the paper", cards: [figure])]),
            card("turn", "Protons turn a ring", ["Protons flow back through a motor, and their flow turns a ring in it."], heading: "A Turning Motor"),
            control,
            card("three", "Each turn makes three ATP", ["The turning shaft presses on the head of the motor, which joins ADP and phosphate."],
                 heading: "What Comes Out of It All, and Where It Goes Next", drawing: "cells"),
        ]
        func chapter(_ number: Int, _ name: String, _ detail: String, _ words: [String], _ cards: [ConceptStory.Card]) -> ConceptStory.Card {
            ConceptStory.Card(id: "chapter-\(number)", title: "Chapter \(number): \(name)", label: "\(number) \(name)", detail: detail, words: words,
                              drawing: number == 1 ? "wheel" : "cells", source: "ch1",
                              rows: [ConceptStory.Row(id: "row-chapter-\(number)", name: "The story of chapter \(number)", cards: cards)])
        }
        return ConceptStory(
            title: "How a cell makes ATP", ground: "#0e3690", note: "Made from a sample book. The drawings are illustrations.", chapters: true,
            sources: ["ch1": .init(id: "src_1", name: "chapter 1")], drawings: ["drawings.js"], codes: ["old1": "voltage"],
            cards: [
                chapter(1, "The Motor", "How a Flow Becomes a Turn", ["Almost every cell on Earth runs on a motor that is turned by protons."], first),
                chapter(2, "The Chain", "Where the Protons Come From", ["The protons are pumped out with the energy of electrons from food."],
                        [card("electrons", "Electrons pass down a chain", ["Each protein passes them on to the next."], heading: "Four Proteins"),
                         card("oxygen", "Oxygen takes them at the end", ["That is why we breathe."], heading: "Four Proteins", drawing: "cells")]),
                chapter(3, "When It Leaks", "Heat, Hunger and Age", ["A leak lets protons back without making ATP."],
                        [card("fat", "Brown fat makes heat this way", ["A baby keeps warm with it."])]),
            ]
        )
    }()

    static let json: String = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(story) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }()

    private static let drawings = """
    const DRAWINGS={
    wheel:t=>`<g transform="translate(200 130) rotate(${t*30})">${[0,1,2,3,4,5,6,7].map(i=>`<circle r="15" cx="${62*Math.cos(i*Math.PI/4)}" cy="${62*Math.sin(i*Math.PI/4)}" fill="${i%2?'#62ffab':'#8ecbff'}"/>`).join('')}<circle r="30" fill="#ffc65c"/></g><text x="200" y="244" text-anchor="middle" fill="#fff" font-size="15">a ring of eight parts</text>`,
    cells:t=>[0,1,2].map(i=>`<circle cx="${90+i*110}" cy="${130+8*Math.sin(t*2+i)}" r="44" fill="${['#ff9ecb','#ffc65c','#62ffab'][i]}"/><circle cx="${90+i*110}" cy="${130+8*Math.sin(t*2+i)}" r="16" fill="#0b2462"/>`).join(''),
    motor:{control:{type:'range',label:'Protons'},range:[0,10],start:4,init:s=>{s.a=0},text:s=>s.v+' protons a turn',
      live:(t,dt,s)=>{s.a+=dt*s.v*40;return `<g transform="translate(200 120) rotate(${s.a})"><rect x="-70" y="-12" width="140" height="24" rx="12" fill="#ffc65c"/></g>`}}
    };
    """

    private static let figure = """
    <svg xmlns="http://www.w3.org/2000/svg" width="600" height="400" viewBox="0 0 600 400"><rect width="600" height="400" fill="#fff"/>\
    <rect x="280" y="60" width="40" height="230" fill="#8aa"/><ellipse cx="300" cy="80" rx="120" ry="45" fill="#cdd"/><ellipse cx="300" cy="305" rx="80" ry="26" fill="#e9b872"/></svg>
    """
}
#endif
