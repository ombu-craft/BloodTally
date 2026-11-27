local ADDON, KB = ...

-- What's new, as players see it in the game (/btally news). Newest first. Each item
-- has a text per language; a missing language falls back to English.
--
-- Keep items short and player-facing. The full history, with more detail, lives in
-- CHANGELOG.md (also pasted into each CurseForge upload). The window only shows the
-- newest MAX_NEWS versions (UI/Intro.lua), so old entries here can be deleted at any time.

KB.Changelog = {
    {
        version = "0.13.1", date = { 2026, 11, 26 },
        items = {
            { en = "Kills made while in a group are marked as \"Group kill\": in a group the game gives the kill to every nearby member, so someone else may have landed it.",
              es = "Las kills hechas en grupo se marcan como \"Kill grupo\": en grupo el juego da la kill a todos los miembros cercanos, así que pudo haberla hecho otro.",
              pt = "As kills feitas em grupo aparecem como \"Kill grupo\": em grupo o jogo dá a kill a todos os membros próximos, então outro pode ter feito." },
            { en = "The detail of a group kill shows your party: class icon, name and level of each member.",
              es = "El detalle de una kill en grupo muestra tu party: ícono de clase, nombre y nivel de cada miembro.",
              pt = "O detalhe de uma kill em grupo mostra a sua party: ícone de classe, nome e nível de cada membro." },
            { en = "The record detail is taller and in two columns, so long lines (like who else hit you) no longer spill out.",
              es = "El detalle de un registro es más alto y en dos columnas, así las líneas largas (como quién más te golpeó) ya no se salen.",
              pt = "O detalhe de um registro é mais alto e em duas colunas, assim as linhas longas (como quem mais atacou você) não saem mais do quadro." },
        },
    },
    {
        version = "0.13.0", date = { 2026, 11, 26 },
        items = {
            { en = "New welcome window, with a quick setup for language, theme, sharing, the minimap button and alerts.",
              es = "Nueva ventana de bienvenida, con una configuración rápida de idioma, tema, compartir, botón del minimapa y alertas.",
              pt = "Nova janela de boas-vindas, com uma configuração rápida de idioma, tema, compartilhamento, botão do minimapa e alertas." },
            { en = "This What's new tab, next to the welcome: /btally news, or the button in Settings.",
              es = "Esta pestaña de novedades, junto a la bienvenida: /btally news, o el botón en Ajustes.",
              pt = "Esta aba de novidades, ao lado das boas-vindas: /btally news, ou o botão em Ajustes." },
            { en = "BloodTally now has its own page in the game's Options > AddOns.",
              es = "BloodTally ahora tiene su propia página en Opciones > AddOns del juego.",
              pt = "O BloodTally agora tem sua própria página em Opções > AddOns do jogo." },
            { en = "After an update, a line in chat tells you the new version.",
              es = "Después de una actualización, una línea en el chat te avisa la nueva versión.",
              pt = "Depois de uma atualização, uma linha no chat avisa a nova versão." },
            { en = "My Records shows your own level in each fight (column and detail).",
              es = "Mis registros muestra tu propio nivel en cada pelea (columna y detalle).",
              pt = "Meus registros mostra o seu próprio nível em cada luta (coluna e detalhe)." },
        },
    },
    {
        version = "0.12.1", date = { 2026, 11, 23 },
        items = {
            { en = "The record detail shows the guild you were in at the time.",
              es = "El detalle de un registro muestra la hermandad en la que estabas en ese momento.",
              pt = "O detalhe de um registro mostra a guilda em que você estava naquele momento." },
            { en = "Deaths from before you installed the addon now count in your totals.",
              es = "Las muertes de antes de instalar el addon ahora cuentan en tus totales.",
              pt = "As mortes de antes de instalar o addon agora contam nos seus totais." },
            { en = "Fixed duplicated leaderboard entries when a member's data changed.",
              es = "Corregidas entradas duplicadas en la clasificación cuando cambiaban los datos de un miembro.",
              pt = "Corrigidas entradas duplicadas na classificação quando os dados de um membro mudavam." },
        },
    },
    {
        version = "0.12.0", date = { 2026, 11, 22 },
        items = {
            { en = "The leaderboard is now per guild: only kills made while in it count.",
              es = "La clasificación ahora es por hermandad: solo cuentan las kills hechas estando en ella.",
              pt = "A classificação agora é por guilda: só contam as kills feitas enquanto estava nela." },
            { en = "Kills from before you installed the addon count in your personal totals.",
              es = "Las kills de antes de instalar el addon cuentan en tus totales personales.",
              pt = "As kills de antes de instalar o addon contam nos seus totais pessoais." },
            { en = "Totals can be filtered by guild.",
              es = "Los totales se pueden filtrar por hermandad.",
              pt = "Os totais podem ser filtrados por guilda." },
        },
    },
}
