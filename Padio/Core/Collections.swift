import Foundation

/// Hand-picked film franchises, in watch order. Artwork comes from Metahub by IMDb id.
enum Collections {
    struct Film { let id: String; let name: String; let year: String }
    struct Collection { let key: String; let name: String; let cover: String; let films: [Film] }

    static func poster(_ imdb: String) -> URL? { URL(string: "https://images.metahub.space/poster/medium/\(imdb)/img") }
    static func background(_ imdb: String) -> URL? { URL(string: "https://images.metahub.space/background/medium/\(imdb)/img") }

    static func items(_ c: Collection) -> [MediaItem] {
        c.films.map { f in
            MediaItem(id: f.id, source: .stremio, type: "movie", name: f.name, poster: poster(f.id), background: background(f.id),
                      overview: nil, year: f.year, rating: nil, resumeEpisode: nil, resumeSeconds: nil)
        }
    }

    static func find(_ item: MediaItem) -> Collection? {
        all.first { "collection:\($0.key)" == item.id }
    }

    static let all: [Collection] = [
        Collection(key: "starwars", name: "Star Wars", cover: "tt2527338", films: [
            Film(id: "tt0120915", name: "Episode I · The Phantom Menace", year: "1999"),
            Film(id: "tt0121765", name: "Episode II · Attack of the Clones", year: "2002"),
            Film(id: "tt0121766", name: "Episode III · Revenge of the Sith", year: "2005"),
            Film(id: "tt3778644", name: "Solo: A Star Wars Story", year: "2018"),
            Film(id: "tt3748528", name: "Rogue One", year: "2016"),
            Film(id: "tt0076759", name: "Episode IV · A New Hope", year: "1977"),
            Film(id: "tt0080684", name: "Episode V · The Empire Strikes Back", year: "1980"),
            Film(id: "tt0086190", name: "Episode VI · Return of the Jedi", year: "1983"),
            Film(id: "tt2488496", name: "Episode VII · The Force Awakens", year: "2015"),
            Film(id: "tt2527336", name: "Episode VIII · The Last Jedi", year: "2017"),
            Film(id: "tt2527338", name: "Episode IX · The Rise of Skywalker", year: "2019"),
        ]),
        Collection(key: "mcu", name: "Marvel Cinematic Universe", cover: "tt4154796", films: [
            Film(id: "tt0371746", name: "Iron Man", year: "2008"),
            Film(id: "tt0800080", name: "The Incredible Hulk", year: "2008"),
            Film(id: "tt1228705", name: "Iron Man 2", year: "2010"),
            Film(id: "tt0800369", name: "Thor", year: "2011"),
            Film(id: "tt0458339", name: "Captain America: The First Avenger", year: "2011"),
            Film(id: "tt0848228", name: "The Avengers", year: "2012"),
            Film(id: "tt1300854", name: "Iron Man 3", year: "2013"),
            Film(id: "tt1981115", name: "Thor: The Dark World", year: "2013"),
            Film(id: "tt1843866", name: "Captain America: The Winter Soldier", year: "2014"),
            Film(id: "tt2015381", name: "Guardians of the Galaxy", year: "2014"),
            Film(id: "tt2395427", name: "Avengers: Age of Ultron", year: "2015"),
            Film(id: "tt0478970", name: "Ant-Man", year: "2015"),
            Film(id: "tt3498820", name: "Captain America: Civil War", year: "2016"),
            Film(id: "tt1211837", name: "Doctor Strange", year: "2016"),
            Film(id: "tt3896198", name: "Guardians of the Galaxy Vol. 2", year: "2017"),
            Film(id: "tt2250912", name: "Spider-Man: Homecoming", year: "2017"),
            Film(id: "tt3501632", name: "Thor: Ragnarok", year: "2017"),
            Film(id: "tt1825683", name: "Black Panther", year: "2018"),
            Film(id: "tt4154756", name: "Avengers: Infinity War", year: "2018"),
            Film(id: "tt5095030", name: "Ant-Man and the Wasp", year: "2018"),
            Film(id: "tt4154664", name: "Captain Marvel", year: "2019"),
            Film(id: "tt4154796", name: "Avengers: Endgame", year: "2019"),
            Film(id: "tt6320628", name: "Spider-Man: Far From Home", year: "2019"),
        ]),
        Collection(key: "lotr", name: "Middle-earth", cover: "tt0167260", films: [
            Film(id: "tt0120737", name: "The Fellowship of the Ring", year: "2001"),
            Film(id: "tt0167261", name: "The Two Towers", year: "2002"),
            Film(id: "tt0167260", name: "The Return of the King", year: "2003"),
            Film(id: "tt0903624", name: "The Hobbit: An Unexpected Journey", year: "2012"),
            Film(id: "tt1170358", name: "The Hobbit: The Desolation of Smaug", year: "2013"),
            Film(id: "tt2310332", name: "The Hobbit: The Battle of the Five Armies", year: "2014"),
        ]),
        Collection(key: "hp", name: "Harry Potter", cover: "tt0926084", films: [
            Film(id: "tt0241527", name: "Philosopher's Stone", year: "2001"),
            Film(id: "tt0295297", name: "Chamber of Secrets", year: "2002"),
            Film(id: "tt0304141", name: "Prisoner of Azkaban", year: "2004"),
            Film(id: "tt0330373", name: "Goblet of Fire", year: "2005"),
            Film(id: "tt0373889", name: "Order of the Phoenix", year: "2007"),
            Film(id: "tt0417741", name: "Half-Blood Prince", year: "2009"),
            Film(id: "tt0926084", name: "Deathly Hallows: Part 1", year: "2010"),
            Film(id: "tt1201607", name: "Deathly Hallows: Part 2", year: "2011"),
        ]),
        Collection(key: "matrix", name: "The Matrix", cover: "tt0133093", films: [
            Film(id: "tt0133093", name: "The Matrix", year: "1999"),
            Film(id: "tt0234215", name: "The Matrix Reloaded", year: "2003"),
            Film(id: "tt0242653", name: "The Matrix Revolutions", year: "2003"),
            Film(id: "tt10838180", name: "The Matrix Resurrections", year: "2021"),
        ]),
    ]
}

extension Collections.Collection: Identifiable { var id: String { key } }
