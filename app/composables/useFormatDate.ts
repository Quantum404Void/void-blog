function parseCalendarDate(input: string): Date | null {
  if (!input) return null
  const dateOnly = input.match(/^(\d{4})-(\d{2})-(\d{2})$/)
  if (dateOnly) {
    const [, y, m, d] = dateOnly
    return new Date(Number(y), Number(m) - 1, Number(d), 12, 0, 0)
  }
  const parsed = new Date(input)
  return Number.isNaN(parsed.getTime()) ? null : parsed
}

export function useFormatDate() {
  function formatDate(d: string) {
    const parsed = parseCalendarDate(d)
    if (!parsed) return d
    return parsed.toLocaleDateString('zh-CN', { year: 'numeric', month: '2-digit', day: '2-digit' })
  }

  function formatDateLong(d: string) {
    const parsed = parseCalendarDate(d)
    if (!parsed) return d
    return parsed.toLocaleDateString('zh-CN', { year: 'numeric', month: 'long', day: 'numeric' })
  }

  function formatMonthDay(d: string) {
    const parsed = parseCalendarDate(d)
    if (!parsed) return d
    return parsed.toLocaleDateString('zh-CN', { month: '2-digit', day: '2-digit' })
  }

  return { formatDate, formatDateLong, formatMonthDay }
}
