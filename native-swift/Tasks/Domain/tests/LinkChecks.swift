import Foundation
@testable import TasksDomain

func linkChecks(_ checks: Checks) throws {
    let kept = ["https://github.com/a/b?tab=readme#uso", "file:///Users/a/Contrato%20final.pdf", "message:%3Cabc@mail.es%3E", "http://localhost:3000/x"]
    try checks.check("pages, files and messages are kept as they are", kept.allSatisfy { TaskLink.clean($0) == $0 })
    try checks.check("anything else is not a link", ["javascript:alert(1)", "about:blank", "data:text/html,x", "chrome://settings", "file://servidor/x", "https://", "hola", "", "https://a.es/" + String(repeating: "x", count: 2000)].allSatisfy { TaskLink.clean($0) == nil })
    try checks.check("never a user, a password or a session", TaskLink.clean("https://ana:1234@a.es/p?q=1&Token=x&b=2") == "https://a.es/p?q=1&b=2" && TaskLink.clean("https://a.es/p?password=x") == "https://a.es/p"
        && TaskLink.clean("https://a.es/#access_token=abc&x=1") == "https://a.es/")
    let odd = ["https://a.com/#=", "https://a.com/#a=1&=", "https://a.com/#&", "https://a.com/#?", "https://a.com/#=?=&?", "https://a.com/?", "https://a.com/?&=&", "https://a.com/?=1", "https://a.com/#token", "message:=&?#=", "file:///#="]
    try checks.check("odd links, which anyone can send, never break it", odd.map { TaskLink.clean($0) }.prefix(2) == ["https://a.com/#=", "https://a.com/#a=1&="] && TaskLink.clean("https://a.com/#token") == "https://a.com/")
    try checks.check("read back from notes, whatever is around it", TaskLink.first(in: "Mirar esto (https://es.wikipedia.org/wiki/A_(b)).\nhttps://otra.es") == "https://es.wikipedia.org/wiki/A_(b)"
        && TaskLink.first(in: "[Guía](https://a.es/b)") == "https://a.es/b" && TaskLink.first(in: "sin enlace: a.es") == nil && TaskLink.first(in: nil) == nil)
    try checks.check("added below the notes, never over them, once", TaskLink.adding("https://a.es", to: "Mis notas") == "Mis notas\n\nhttps://a.es" && TaskLink.adding("https://a.es", to: "ver https://a.es") == "ver https://a.es" && TaskLink.adding("https://a.es/1", to: "https://a.es/12") == "https://a.es/12\n\nhttps://a.es/1"
        && TaskLink.adding("https://a.es", to: nil) == "https://a.es" && TaskLink.adding(nil, to: "x") == "x")
    try checks.check("named in a word", kept.map(TaskLink.name) == ["github.com", "Contrato final.pdf", "Correo", "localhost"])
}
