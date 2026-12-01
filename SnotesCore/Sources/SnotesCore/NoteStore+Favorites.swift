import Foundation

/// Favorite notes come first in the list, in an order the user chooses.
extension NoteStore {
    /// The favorites that are in the folder, in order.
    public var favoriteNotes: [Note] {
        Array(notes.prefix { isFavorite($0.id) })
    }

    public func isFavorite(_ id: Note.ID) -> Bool {
        favorites.contains(id)
    }

    /// A new favorite goes after the others.
    public func setFavorite(_ id: Note.ID, _ isFavorite: Bool) {
        changeFavorites { favorites in
            if !isFavorite {
                favorites.removeAll { $0 == id }
            } else if !favorites.contains(id) {
                favorites.append(id)
            }
        }
    }

    /// Moves a favorite above another, or after them all if `target` is nil.
    public func moveFavorite(_ id: Note.ID, before target: Note.ID?) {
        guard id != target else { return }
        changeFavorites { favorites in
            guard let from = favorites.firstIndex(of: id) else { return }
            favorites.remove(at: from)
            let to = target.flatMap { favorites.firstIndex(of: $0) }
            favorites.insert(id, at: to ?? favorites.endIndex)
        }
    }

    public func canMoveFavorite(_ id: Note.ID, by offset: Int) -> Bool {
        let shown = favoriteNotes.map(\.id)
        guard let index = shown.firstIndex(of: id) else { return false }
        return shown.indices.contains(index + offset)
    }

    /// Moves a favorite up (-1) or down (1) one place.
    public func moveFavorite(_ id: Note.ID, by offset: Int) {
        guard abs(offset) == 1, canMoveFavorite(id, by: offset) else { return }
        let shown = favoriteNotes.map(\.id)
        let index = shown.firstIndex(of: id)!
        // Moving down means going above the note after the next one.
        let target = offset < 0 ? index - 1 : index + 2
        moveFavorite(id, before: shown.indices.contains(target) ? shown[target] : nil)
    }

    /// Keeps a note's place when its file gets a new name. A name that is being
    /// taken over loses whatever was remembered about it.
    func renameFavorite(_ old: Note.ID?, to new: Note.ID) {
        // Most notes are not favorites; leave the file alone for those. While
        // it is downloading, what it holds is not yet known.
        let isRemembered = isFavorite(new) || (old.map(isFavorite) ?? false)
        guard isRemembered || favoritesDownload != nil else { return }
        changeFavorites { favorites in
            guard old != new else { return }
            let index = old.flatMap { favorites.firstIndex(of: $0) }
            if let index {
                favorites[index] = new
            }
            favorites = favorites.enumerated()
                .filter { $0.element != new || $0.offset == index }
                .map(\.element)
        }
    }
}
