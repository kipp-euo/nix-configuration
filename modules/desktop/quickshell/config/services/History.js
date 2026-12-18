// Mutate a bounded buffer in place. Only consumers of a visible graph
// materialize a chronological array, shared until the next sample.
function create() {
    return { items: [], next: 0, ordered: null }
}

function append(buffer, sample, capacity) {
    buffer.items[buffer.next] = sample
    buffer.next = (buffer.next + 1) % capacity
    buffer.ordered = null
}

function read(buffer) {
    if (!buffer.ordered) {
        const items = buffer.items
        buffer.ordered = buffer.next === items.length
            ? items.slice()
            : items.slice(buffer.next).concat(items.slice(0, buffer.next))
    }
    return buffer.ordered
}
